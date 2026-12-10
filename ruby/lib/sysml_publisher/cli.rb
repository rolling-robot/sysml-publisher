# Copyright 2026 Petr Mukhachev
# SPDX-License-Identifier: MIT

require "logger"
require "optparse"
require "uri"

module SysmlPublisher
  # Error is a failure the tool reports; a UsageError is one the user caused
  # and is reported without a backtrace, at exit 2.
  class Error < StandardError; end
  class UsageError < Error; end

  # DiagnosticsError reports a model with errors (ER-2).
  class DiagnosticsError < Error
    attr_reader :errors

    def initialize(errors)
      @errors = errors
      super(format("model has %d error(s):\n%s", errors.length, errors.join("\n")))
    end
  end

  # ErrNoModelFiles is raised when the model folder holds no model files (ER-3).
  ErrNoModelFiles = Class.new(Error).new("no model files")

  # Exit codes.
  ExitOK = 0
  ExitFailure = 1
  ExitUsage = 2
  ExitInterrupted = 130 # 128 + SIGINT, as shells report it

  # CLI is the command's wiring: flags, the config file (CFG-1..CFG-6),
  # logging, and the pipeline's stages, each logged once here — never in the
  # packages, which return errors and raise exceptions for the caller to log.
  class CLI
    def self.run(argv:, stderr: $stderr, stdout: $stdout)
      new(stderr:, stdout:).run(argv)
    end

    def initialize(stderr: $stderr, stdout: $stdout)
      @stderr = stderr
      @stdout = stdout
      @logger = nil
    end

    def run(argv)
      opts = parse(argv)
      @logger = make_logger(opts[:log_format], opts[:verbose])

      # The config file: an explicit -config must exist; the default name
      # may not. A flag the user gave wins over the file, the file over the
      # flag's default (CFG-3).
      cfg = Config.load(opts[:config].empty? ? Config::DefaultConfigFile : opts[:config],
                        must_exist: !opts[:config].empty?)
      model_path = opts[:given][:model] ? opts[:model] : (cfg.source_dir.empty? ? opts[:model] : cfg.source_dir)
      site_path = opts[:given][:out] ? opts[:out] : (cfg.site_dir.empty? ? opts[:out] : cfg.site_dir)
      api = opts[:given][:api] ? opts[:api] : (cfg.source_api.empty? ? opts[:api] : cfg.source_api)
      if api.empty?
        raise UsageError, "no SysML service address (CLI-9): start a sysml-grpc service and name it with -api ADDR, or [source] api in #{Config::DefaultConfigFile}"
      end

      # "local" names no service: it says the tool starts one of its own for
      # this run and stops it after (CLI-9). A service that cannot be
      # started is a failure, named why (ER-1).
      if api == "local"
        address, stop = Service.start
        @logger.info("started a local SysML service", address:)
        at_exit { stop.call }
        api = address
      end

      publish(model_path, api, site_path, opts[:dot], Site::Options.new(title: cfg.site_title, base_url: cfg.site_base_url))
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
    rescue Error, StandardError => e
      @logger&.error("publishing failed; nothing written", error: e)
      ExitFailure
    end

    private

    def parse(argv)
      opts = { api: "", model: "./model", out: "./site", config: "", verbose: false,
               log_format: "text", dot: "dot", given: {} }
      parser = OptionParser.new do |o|
        o.banner = "Usage: sysml-publish -api ADDR [-config FILE] [-model DIR] [-out DIR] [-v] [-log-format text|json] [-dot CMD]\n\n" \
                   "Builds a static HTML page tree from the AsciiDoc textual representations of a SysML v2 model, parsed by a sysml-grpc service.\n"
        o.on("-api ADDR", "address of the SysML v2 service (sysml-grpc) that parses the model and answers the reads (CLI-9); for example localhost:50051, or local to start one for this run and stop it after")
        o.on("-model DIR", "folder holding the SysML model files (*.sysml, *.kerml), searched recursively")
        o.on("-out DIR", "folder to write the pages to; replaced on every run")
        o.on("-config FILE", "configuration file (TOML); #{Config::DefaultConfigFile} in the working directory when unset (CFG-1)")
        o.on("-v", "also log debug records: the duration of every stage and page")
        o.on("-log-format FORMAT", %w[text json], "format of the log on stderr: text or json")
        o.on("-dot CMD", "Graphviz's dot command, which lays out a sysml-view whose renderer is dot (the default)")
      end
      parser.parse!(into: opts)
      raise UsageError, "unexpected argument #{argv.last.inspect}" unless argv.empty?

      opts
    rescue OptionParser::ParseError => e
      raise UsageError, e.message
    ensure
      # given: which flags the user actually gave (A flag the user gave
      # wins over the config file, CFG-3). verbose's false default must
      # not count as given, so the check is truthiness beyond false.
      opts[:given] = GIVENS.to_h { |flag| [flag, !opts[flag].nil? && opts[flag] != "" && opts[flag] != false] }
      %i[api model out config log_format dot].each { |k| opts[k] = opts[k].to_s }
    end

    GIVENS = %i[api model out config verbose log_format dot].freeze

    # make_logger is the logger for format ("text" or "json"), at DEBUG
    # level when verbose and INFO otherwise. Text records leave out the
    # time, which a person watching the run does not need; JSON keeps it
    # for log tooling.
    def make_logger(format, verbose)
      level = verbose ? Logger::DEBUG : Logger::INFO
      case format
      when "text"
        Log.new(@stderr, level:, formatter: TextLogFormatter)
      when "json"
        Log.new(@stderr, level:, formatter: JsonLogFormatter)
      else
        raise UsageError, "unknown -log-format #{format.inspect}: want text or json"
      end
    end

    # Log record is the run's message shape: a level, a message, and keyword
    # pairs, like a log/slog record. The formatters write them text or JSON.
    TextLogFormatter = proc do |severity, _time, _progname, msg|
      pairs = msg.is_a?(Array) ? msg : [msg.to_s, {}]
      line = pairs[1].map { |k, v| "#{k}=#{CLI.format_log_value(v)}" }.join(" ")
      "#{severity.slice(0, 4).downcase} #{pairs[0]}" + (line.empty? ? "" : " #{line}") + "\n"
    end

    JsonLogFormatter = proc do |severity, time, _progname, msg|
      pairs = msg.is_a?(Array) ? msg : [msg.to_s, {}]
      require "json"
      JSON.generate({ level: severity.downcase, time: time.utc.strftime("%Y-%m-%dT%H:%M:%SZ"), msg: pairs[0] }
        .merge(pairs[1].transform_values { |v| CLI.format_log_value(v) })) + "\n"
    end

    def self.format_log_value(v)
      case v
      when String, Integer, Float, true, false, nil then v.inspect
      else v.to_s
      end
    end

    # publish builds the site of the model in model_dir into out_dir; the
    # model is parsed by the SysML service at api (DS-1, CLI-9), dot_cmd
    # lays out the diagrams sysml-view shows (views), and site_opts carry
    # the config file's site title and base URL (CFG-4, CFG-5).
    def publish(model_dir, api, out_dir, dot_cmd, site_opts)
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      stage = Process.clock_gettime(Process::CLOCK_MONOTONIC)

      m = ModelFolder.new(dir: model_dir, api:, logger: @logger).load
      @logger.debug("model loaded", folder: model_dir, files: m.files.length, elements: m.element_count,
                    warnings: m.warnings.length, duration: elapsed(stage))
      m.warnings.each { |w| @logger.warn("model warning", diagnostic: w) }

      stage = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      t = Tree.build(model: m)
      documented = t.pages.count(&:documented?)
      @logger.debug("page tree built", pages: t.pages.length, documented:,
                    queries: m.stats.queries, element_reads: m.stats.reads, cache_hits: m.stats.hits,
                    duration: elapsed(stage))
      t.warnings.each { |w| @logger.warn(w) }
      if documented.zero?
        @logger.warn("no element has an AsciiDoc representation; writing the landing page only")
      end

      stage = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      s = Site.render(tree: t, logger: @logger, views: Views::InProcess.new(model: m.model, dot: dot_cmd), options: site_opts)
      @logger.debug("pages rendered", pages: t.pages.length + 1, duration: elapsed(stage))
      s.warnings.each { |w| @logger.warn(w) }

      # Interrupted after rendering: still write nothing.
      stage = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      s.write(out_dir)
      @logger.debug("site written", files: s.files.length, duration: elapsed(stage))
      t.pages.each do |n|
        @logger.info("page written", element: n.qualified_name, empty: !n.documented?,
                     path: File.join(out_dir, n.dir, "index.html"))
      end
      @logger.info("site published", pages: t.pages.length, landing: File.join(out_dir, "index.html"),
                   duration: elapsed(started))
    end

    def elapsed(from)
      d = Process.clock_gettime(Process::CLOCK_MONOTONIC) - from
      "#{(d * 1000).round(2)}ms"
    end
  end
end
