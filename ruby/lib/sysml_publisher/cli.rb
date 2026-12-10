# Copyright 2026 Petr Mukhachev
# SPDX-License-Identifier: MIT

require "optparse"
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
      settings = precedence(opts, given, Config.load(config_path(opts), must_exist: given[:config]))
      if settings[:api].empty?
        raise UsageError, "no SysML service address (CLI-9): start a sysml-grpc service and name it with -api ADDR, or [source] api in #{Config::DefaultConfigFile}"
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

      code = publish(settings[:model], api, settings[:out], opts[:dot],
                     Site::Options.new(title: settings[:title], base_url: settings[:base_url]))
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
      # failed, and whether the run was interrupted or not.
      @service_stop&.call
    end

    private

    # parse reads the flags. Each flag that accepts a value records itself
    # in given as it parses (OptionParser's designed use), so precedence
    # never has to infer "was this flag given" from its value.
    def parse(argv)
      opts = { api: "", model: "./model", out: "./site", config: nil,
               verbose: false, log_format: "text", dot: "dot" }
      given = {}
      parser = OptionParser.new do |o|
        o.banner = "Usage: sysml-publish -api ADDR [-config FILE] [-model DIR] [-out DIR] [-v] [-log-format text|json] [-dot CMD]\n\n" \
                   "Builds a static HTML page tree from the AsciiDoc textual representations of a SysML v2 model, parsed by a sysml-grpc service.\n"
        o.on("-api ADDR", "address of the SysML v2 service (sysml-grpc) that parses the model and answers the reads (CLI-9); for example localhost:50051, or local to start one for this run and stop it after") { |v| opts[:api] = v; given[:api] = true }
        o.on("-model DIR", "folder holding the SysML model files (*.sysml, *.kerml), searched recursively") { |v| opts[:model] = v; given[:model] = true }
        o.on("-out DIR", "folder to write the pages to; replaced on every run") { |v| opts[:out] = v; given[:out] = true }
        o.on("-config FILE", "configuration file (TOML); #{Config::DefaultConfigFile} in the working directory when unset (CFG-1)") { |v| opts[:config] = v; given[:config] = true }
        o.on("-v", "also log debug records: the duration of every stage and page") { opts[:verbose] = true; given[:verbose] = true }
        o.on("-log-format FORMAT", %w[text json], "format of the log on stderr: text or json") { |v| opts[:log_format] = v; given[:log_format] = true }
        o.on("-dot CMD", "Graphviz's dot command, which lays out a sysml-view whose renderer is dot (the default)") { |v| opts[:dot] = v; given[:dot] = true }
      end
      parser.parse!(argv)
      raise UsageError, "unexpected argument #{argv.last.inspect}" unless argv.empty?

      [opts, given]
    rescue OptionParser::ParseError => e
      raise UsageError, e.message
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
    # Config.load has checked.
    def precedence(opts, given, cfg)
      {
        model: resolve(given[:model], opts[:model], cfg.source_dir),
        out: resolve(given[:out], opts[:out], cfg.site_dir),
        api: resolve(given[:api], opts[:api], cfg.source_api),
        title: cfg.site_title,
        base_url: cfg.site_base_url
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

      def text(_severity, _time, _progname, msg)
        message, keywords = unpack(msg)
        line = keywords.map { |k, v| "#{k}=#{value(v)}" }.join(" ")
        "#{message}" + (line.empty? ? "" : " #{line}") + "\n"
      end

      def json(severity, time, _progname, msg)
        require "json"
        message, keywords = unpack(msg)
        JSON.generate({ level: severity.downcase, time: time.utc.strftime("%Y-%m-%dT%H:%M:%SZ"), msg: message }
          .merge(keywords.transform_values { |v| value(v) })) + "\n"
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

      # The formatters as Logger wants them: level, time, progname, msg.
      Text = method(:text)
      Json = method(:json)
    end

    # publish builds the site of the model in model_dir into out_dir; the
    # model is parsed by the SysML service at api (DS-1, CLI-9), dot_cmd
    # lays out the diagrams sysml-view shows (views), and site_opts carry
    # the config file's site title and base URL (CFG-4, CFG-5).
    def publish(model_dir, api, out_dir, dot_cmd, site_opts)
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
      s = Site.render(tree: t, logger: @logger, views: Views::InProcess.new(model: m.model, dot: dot_cmd), options: site_opts)
      @logger.debug("pages rendered", pages: t.pages.length + 1, duration: elapsed(stage))
      s.warnings.each { |w| @logger.warn(w) }

      # Interrupted after rendering: still write nothing.
      stage = monotonic
      s.write(out_dir)
      @logger.debug("site written", files: s.files.length, duration: elapsed(stage))
      t.pages.each do |n|
        @logger.info("page written", element: n.qualified_name, empty: !n.documented?,
                     path: File.join(out_dir, n.dir, "index.html"))
      end
      @logger.info("site published", pages: t.pages.length, landing: File.join(out_dir, "index.html"),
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
