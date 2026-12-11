# Copyright 2026 Petr Mukhachev
# SPDX-License-Identifier: MIT

module SysmlPublisher
  # ModelFolder hands a folder of SysML v2 files to a sysml-grpc service and
  # opens the parsed model for reading (DS-1, DS-2, DS-4). The tool does not
  # parse: the service parses the model, holds it, and answers the tool's
  # reads.
  class ModelFolder
    # The capabilities the tool needs of the service (ER-1): parse_sources
    # to send the model as documents, query and element_properties for the
    # reads the tree and macros make, render_view and render_view_form for
    # sysml-view, and evaluate_subject because a service without it would
    # silently evaluate sysml-value against declared defaults instead of
    # the page's element.
    RequiredCapabilities = %w[
      parse_sources query element_properties render_view render_view_form
      evaluate_subject
    ].freeze

    # folder is a folder of *.sysml and *.kerml files, searched recursively
    # and handed to the service as the documents of one model. api is the
    # service's address. client is the client of it, Client (gRPC) when
    # not given; ConnectClient fits (DS-5), answering Client's interface.
    # logger receives debug records (stage durations); nil logs nothing.
    def initialize(dir:, api:, logger: nil, client: nil)
      @dir = dir
      @api = api
      @logger = logger
      @client = client
    end

    # load dials the service at api, checks it serves what the tool needs,
    # sends every model file as one document of a ParseSources model (DS-2),
    # and opens the result for reading. The client stays open until
    # Model#close; the service keeps the model (DS-1): what is held here is
    # the files' paths, the diagnostics, and the read caches.
    def load
      if @api.empty?
        raise Error, "no SysML service address: give -api ADDR (or [source] api) of a sysml-grpc service"
      end
      files = self.class.model_files(@dir)

      client = @client || Client.new(@api)
      begin
        # Dial connects lazily; this is the call that reaches the service,
        # so an unreachable one fails here, naming the address (ER-1).
        info = client.server_info
      rescue StandardError => e
        client.close
        raise Error, "reaching the SysML service at #{@api}: #{e.message}"
      end
      missing = RequiredCapabilities.reject { |c| info.has?(c) }
      if missing.any?
        client.close
        raise Error, "the SysML service at #{@api} does not serve #{missing.join(', ')}"
      end
      # What served the run is in the log (ER-1): the address, the
      # service's version and the capabilities it answered — the preflight
      # checked them, the record keeps them, so two runs' logs can be
      # compared by what served them.
      log&.debug("service ready", address: @api, version: info.version,
                 capabilities: info.capabilities.join(","))

      # The files are read and sent as the documents of one model (DS-2);
      # the tool parses nothing and holds no parsed model (DS-1). Inline
      # documents are named by their path, which is what diagnostics
      # report, and .kerml ones say their language, which content alone
      # cannot carry.
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      documents = files.map do |path|
        { path:, content: File.read(path),
          language: path.end_with?(".kerml") ? Client::LanguageKerML : "" }
      rescue StandardError => e
        client.close
        raise Error, "reading #{path}: #{e.message}"
      end
      parsed = client.parse_sources(documents)
      log&.debug("model parsed", files: files.length, diagnostics: parsed.diagnostics.length,
                 duration: duration(started))

      model = Model.new(client, parsed, logger: log)
      model.files = files
      errors = []
      parsed.diagnostics.each do |d|
        if d.error?
          errors << d.to_s
        else
          model.warnings << d.to_s
        end
      end
      unless errors.empty?
        model.close
        raise DiagnosticsError, errors
      end

      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      model.read_index
      log&.debug("model queried", elements: model.element_count,
                 top_level: model.tops.length, duration: duration(started))
      model
    end

    # Model is a loaded model: the files it came from, the service's
    # warnings, and the read layer. close releases the client; the service
    # keeps running.
    class Model < SysmlPublisher::Model
      attr_accessor :files, :warnings

      def initialize(client, parsed, logger: nil)
        super(client, parsed, logger:)
        @files = []
        @warnings = []
      end
    end

    # model_files lists the model files under dir, sorted so every run
    # sends them in the same order.
    def self.model_files(dir)
      raise Error, "reading model folder: #{dir} is not a folder" unless File.directory?(dir)

      files = Dir.glob(File.join(dir, "**", "*"), File::FNM_DOTMATCH)
                 .reject { |p| File.directory?(p) }
                 .reject { |p| hidden?(p, dir) } # hidden files and folders are not the model
                 .select { |p| %w[.sysml .kerml].include?(File.extname(p)) }
                 .sort
      raise ErrNoModelFiles, dir if files.empty?

      files
    end

    def self.hidden?(path, root)
      rel = path.delete_prefix(root + File::SEPARATOR)
      rel.split(File::SEPARATOR).any? { |seg| seg.start_with?(".") }
    end

    private

    def log
      @logger
    end

    def duration(from)
      d = Process.clock_gettime(Process::CLOCK_MONOTONIC) - from
      "#{(d * 1000).round(2)}ms"
    end
  end
end
