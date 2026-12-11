# Copyright 2026 Petr Mukhachev
# SPDX-License-Identifier: MIT


require "uri"

module SysmlPublisher
  # CLI is the command's wiring: flags, the config file (CFG-1..CFG-6),
  # logging, and the pipeline's stages, each logged once here — never in the
  # packages, which return errors and raise exceptions for the caller to log.
  #
  # The decision logic is pure and testable without a filesystem or service:
  # precedence (a flag the user gave wins over the file, the file over the
  # flag's default, CFG-3) and the log format are functions over plain data.
  # The sequencing itself stays imperative: it is the run's order of side
  # effects.
  class CLI
    # Exit codes.
    ExitOK = 0
    ExitFailure = 1
    ExitUsage = 2
    ExitInterrupted = 130 # 128 + SIGINT, as shells report it

    def self.run(argv:, stderr: $stderr, stdout: $stdout)
      new(stderr:, stdout:).run(argv)
    end

    def initialize(stderr: $stderr, stdout: $stdout)
      @stderr = stderr
      @stdout = stdout
      @logger = nil
      @service_stop = nil
    end

    def run(argv)
      opts, given = parse(argv)
      @logger = make_logger(opts[:log_format], opts[:verbose])
      # SIGTERM cancels the run like Ctrl-C does (CLI-7): the trap raises
      # Interrupt at the next Ruby checkpoint, which the rescue below
      # turns into exit 130 with nothing written. SIGINT already raises
      # Interrupt of its own accord.
      trap("TERM") { raise Interrupt }
      settings = precedence(opts, given, Config.load(config_path(opts), must_exist: given[:config]))
      if settings[:api].empty?
        raise UsageError, "no SysML service address (CLI-9): start a sysml-grpc service and name it with -api ADDR, or [source] api in #{Config::DefaultConfigFile}"
      end
      # The macros files, when named, must exist: a usage error, like
      # -config's file must (CLI-10).
      settings[:macros].each do |file|
        raise UsageError, "the macros file #{file} does not exist (CLI-10)" unless File.file?(file)
      end

      # "local" names no service: it says the tool starts one of its own for
      # this run and stops it after (CLI-9). A service that cannot be
      # started is a failure, named why (ER-1).
      api = settings[:api]
      if api == "local"
        address, @service_stop = Service.start
        @logger.info("started a local SysML service", address:)
        api = address
      end

      # Live preview or a one-shot publish. -serve publishes through the
      # same stages, serves what was written, and republishes on change
      # (CLI-11); its first publish failing fails the run like any
      # publish run does.
      # The preview serves at a port of its own (CLI-11): pages carry
      # canonical links pointing there, when the config file set no base
      # URL (CFG-5) — a one-shot publish leaves them off, as CFG-5 has it.
      base_url = settings[:base_url]
      base_url = "http://localhost:#{opts[:serve]}/" if opts[:serve] && base_url.empty?
      site_opts = Site::Options.new(title: settings[:title], base_url:)
      if opts[:serve]
        Serve.new(publish: -> { publish(settings[:model], api, settings[:out], opts[:dot],
                                        site_opts, settings[:macros]) },
                  model_dir: settings[:model], out_dir: settings[:out],
                  port: opts[:serve], logger: @logger).run
      else
        publish(settings[:model], api, settings[:out], opts[:dot], site_opts, settings[:macros])
      end
      ExitOK
    rescue Interrupt
      # Ctrl-C or SIGTERM cancels the run; nothing is written (CLI-7).
      @logger&.error("interrupted; nothing written")
      ExitInterrupted
    rescue UsageError => e
      @stderr.puts "sysml-publish: #{e.message}"
      ExitUsage
    rescue DiagnosticsError => e
      e.errors.each { |d| @logger&.error("model error", diagnostic: d) }
      @logger&.error("publishing failed: the model has errors; nothing written", errors: e.errors.length)
      ExitFailure
    rescue Error => e
      @logger&.error("publishing failed; nothing written", error: e)
      ExitFailure
    ensure
      # The run's own service is stopped whether publishing succeeded or
      # failed, and whether the run was interrupted or not; the SIGTERM
      # trap is restored, so the signal kills a process that is not
      # inside run.
      @service_stop&.call
      trap("TERM", "DEFAULT") if @logger
    end

    private

    # parse reads the flags, in the Go flag package's shape: single-dash
    # long names (-api, -model, ...), a value-taking flag takes the next
    # argument or the text up to the first space in its own (-api=x),
    # -v is boolean. Each flag that accepts a value records itself in
    # given as it parses, so precedence never has to infer "was this flag
    # given" from its value. -h prints the usage and is no error.
    def parse(argv)
      opts = { api: "", model: "./model", out: "./site", config: nil,
               verbose: false, log_format: "text", dot: "dot", macros: [],
               serve: nil }
      given = {}
      value_flags = {
        api: ->(v) { opts[:api] = v; given[:api] = true },
        model: ->(v) { opts[:model] = v; given[:model] = true },
        out: ->(v) { opts[:out] = v; given[:out] = true },
        config: ->(v) { opts[:config] = v; given[:config] = true },
        log_format: ->(v) { opts[:log_format] = v; given[:log_format] = true },
        dot: ->(v) { opts[:dot] = v; given[:dot] = true },
        macros: ->(v) { opts[:macros] << v; given[:macros] = true },
        serve: ->(v) { opts[:serve] = serve_port(v); given[:serve] = true }
      }
      i = 0
      while i < argv.length
        arg = argv[i]
        if arg == "-h" || arg == "-help"
          @stderr.puts usage
          exit(ExitOK)
        elsif arg == "-v"
          opts[:verbose] = true
          given[:verbose] = true
        # A flag's name is its long name with the hyphens the written
        # form has (-log-format) turned into the underscores its key
        # carries (log_format); the = form stops the name at =.
        elsif arg.start_with?("-") && !arg.start_with?("--")
          name = arg[1..].split("=", 2).first.tr("-", "_").to_sym
          unless value_flags.key?(name)
            raise UsageError, "unknown flag #{arg}"
          end
          if (eq = arg.index("="))
            value_flags[name].call(arg[(eq + 1)..])
          elsif i + 1 >= argv.length
            raise UsageError, "flag #{arg} needs a value"
          else
            i += 1
            value_flags[name].call(argv[i])
          end
        elsif arg.start_with?("-")
          raise UsageError, "unknown flag #{arg}"
        else
          raise UsageError, "unexpected argument #{arg.inspect}"
        end
        i += 1
      end
      [opts, given]
    end

    # serve_port reads the -serve flag's port: an integer between 1 and
    # 65535, or a usage error (CLI-11). 0 is refused: the flag names the
    # port the preview is reached on, not one the kernel may choose.
    def serve_port(v)
      p = Integer(v, exception: false)
      return p if p && p.between?(1, 65_535)

      raise UsageError, "-serve needs a port between 1 and 65535, not #{v.inspect} (CLI-11)"
    end

    # usage is the -h text and the flag list.
    def usage
      <<~USAGE
        Usage: sysml-publish -api ADDR [-config FILE] [-model DIR] [-out DIR] [-serve PORT] [-v] [-log-format text|json] [-dot CMD] [-macros FILE]...

        Builds a static HTML page tree from the AsciiDoc textual representations of a SysML v2 model, parsed by a sysml-grpc service.

          -api ADDR    address of the SysML v2 service (sysml-grpc) that parses the model and answers the reads (CLI-9); for example localhost:50051, or local to start one for this run and stop it after
          -model DIR   folder holding the SysML model files (*.sysml, *.kerml), searched recursively
          -out DIR     folder to write the pages to; replaced on every run
          -serve PORT  live preview (CLI-11): publish once, serve the site folder on PORT with a small HTTP server, and republish whenever the model's files change; a republish that fails keeps the published site; the server stops on Ctrl-C
          -config FILE configuration file (TOML); #{Config::DefaultConfigFile} in the working directory when unset (CFG-1)
          -macros FILE a Ruby file of macros of your own (CLI-10), evaluated with the macros' registry as its context; may be given several times, each file loading after the one before
          -v           also log debug records: the duration of every stage and page
          -log-format  format of the log on stderr: text or json
          -dot CMD     Graphviz's dot command, which lays out a sysml-view whose renderer is dot (the default)
      USAGE
    end

    # config_path is the config file this run reads: the -config path, or
    # the default name in the working directory (CFG-1).
    def config_path(opts)
      opts[:config] || Config::DefaultConfigFile
    end

    # precedence is the pure decision the run makes from the flags and the
    # config file: a flag the user gave wins over the file, the file over
    # the flag's default (CFG-3). The answers are the run's settings; the
    # base URL must be absolute when the file set it (CFG-5), which
    # Config.load has checked. The macros setting is the list of Ruby
    # files (CLI-10): the -macros flags' files when any was given, else
    # the config file's list, else none.
    def precedence(opts, given, cfg)
      macros =
        if given[:macros]
          opts[:macros]
        elsif cfg.macros_files.any?
          cfg.macros_files
        else
          []
        end
      {
        model: resolve(given[:model], opts[:model], cfg.source_dir),
        out: resolve(given[:out], opts[:out], cfg.site_dir),
        api: resolve(given[:api], opts[:api], cfg.source_api),
        title: cfg.site_title,
        base_url: cfg.site_base_url,
        macros:
      }
    end

    # resolve is one setting's source: the flag's value when the user gave
    # it, else the file's value when it has one, else the flag's default.
    def resolve(given_flag, flag_value, file_value)
      return flag_value if given_flag
      return file_value unless file_value.nil? || file_value.empty?

      flag_value
    end

    # make_logger is the logger for format ("text" or "json"), at DEBUG
    # level when verbose and INFO otherwise. Text records leave out the
    # time, which a person watching the run does not need; JSON keeps it
    # for log tooling.
    def make_logger(format, verbose)
      level = verbose ? Logger::DEBUG : Logger::INFO
      case format
      when "text"
        Log.new(@stderr, level:, formatter: Formatters::Text)
      when "json"
        Log.new(@stderr, level:, formatter: Formatters::Json)
      else
        raise UsageError, "unknown -log-format #{format.inspect}: want text or json"
      end
    end

    # Formatters write one log record — a [message, keywords] pair from
    # Log, or a plain message — as text or JSON. A keyword value is
    # formatted as it reads: strings and numbers as themselves, the rest
    # as its text.
    module Formatters
      module_function

      def text(severity, _time, _progname, msg)
        message, keywords = unpack(msg)
        line = keywords.map { |k, v| "#{k}=#{value(v)}" }.join(" ")
        %(level=#{severity} msg=#{quote(message)}) + (line.empty? ? "" : " #{line}") + "\n"
      end

      def quote(s)
        s.match?(/[\s"=]/) ? s.inspect : s
      end

      def json(severity, time, _progname, msg)
        require "json"
        message, keywords = unpack(msg)
        # The values go into JSON as they are: JSON.generate does its
        # own quoting, so a string keyword must not be inspected first —
        # an inspected string would arrive double-quoted, its value
        # carrying literal quote marks (a diagnostic's "file:line" is
        # one; a consumer matching on it would never match).
        JSON.generate({ level: severity.downcase, time: time.utc.strftime("%Y-%m-%dT%H:%M:%SZ"), msg: message }
          .merge(keywords.transform_values { |v| raw_value(v) })) + "\n"
      end

      def unpack(msg)
        msg.is_a?(Array) && msg[1].is_a?(Hash) ? msg : [msg.to_s, {}]
      end

      def value(v)
        case v
        when String, Integer, Float, true, false, nil then v.inspect
        else v.to_s
        end
      end

      # raw_value is a keyword's value as the JSON record carries it:
      # strings, numbers, booleans and nil as themselves, the rest as
      # its text.
      def raw_value(v)
        case v
        when String, Integer, Float, true, false, nil then v
        else v.to_s
        end
      end

      # The formatters as Logger wants them: level, time, progname, msg.
      Text = method(:text)
      Json = method(:json)
    end

    # publish builds the site of the model in model_dir into out_dir; the
    # model is parsed by the SysML service at api (DS-1, CLI-9), dot_cmd
    # lays out the diagrams sysml-view shows (views), and site_opts carry
    # the config file's site title and base URL (CFG-4, CFG-5).
    def publish(model_dir, api, out_dir, dot_cmd, site_opts, macros = [])
      started = monotonic

      stage = monotonic
      m = ModelFolder.new(dir: model_dir, api:, logger: @logger).load
      @logger.debug("model loaded", folder: model_dir, files: m.files.length, elements: m.element_count,
                    warnings: m.warnings.length, duration: elapsed(stage))
      m.warnings.each { |w| @logger.warn("model warning", diagnostic: w) }

      stage = monotonic
      t = Tree.build(model: m)
      documented = t.pages.count(&:documented?)
      @logger.debug("page tree built", pages: t.pages.length, documented:,
                    queries: m.stats.queries, element_reads: m.stats.reads, cache_hits: m.stats.hits,
                    duration: elapsed(stage))
      t.warnings.each { |w| @logger.warn(w) }
      if documented.zero?
        @logger.warn("no element has an AsciiDoc representation; writing the landing page only")
      end

      stage = monotonic
      s = Site.render(tree: t, logger: @logger, views: Views::InProcess.new(model: m, dot: dot_cmd),
                      options: site_opts, macros: macros)
      @logger.debug("pages rendered", pages: t.pages.length + 1, duration: elapsed(stage))
      # Warnings are records with their fields kept apart (CLI-6): the
      # message, the page, the macro, and the location when the macro was
      # found in the model (MC-7, MC-19).
      s.macro_warnings.each do |w|
        kw = { page: w.page, macro: w.macro }
        kw[:location] = w.location unless w.location.empty?
        @logger.warn(w.message, **kw)
      end

      # Interrupted after rendering: still write nothing.
      stage = monotonic
      s.write(out_dir)
      @logger.debug("site written", files: s.files.length, duration: elapsed(stage))
      @logger.debug("manifest written", path: File.join(out_dir, "site.json"))
      t.pages.each do |n|
        @logger.info("page written", element: n.qualified_name, empty: !n.documented?,
                     path: File.join(out_dir, n.dir, "index.html"))
      end
      @logger.info("site published", pages: t.pages.length, landing: File.join(out_dir, "index.html"),
                   queries: m.stats.queries, element_reads: m.stats.reads, cache_hits: m.stats.hits,
                   duration: elapsed(started))
    end

    def monotonic
      Process.clock_gettime(Process::CLOCK_MONOTONIC)
    end

    def elapsed(from)
      d = monotonic - from
      "#{(d * 1000).round(2)}ms"
    end
  end
end
