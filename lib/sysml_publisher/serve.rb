# Copyright 2026 Petr Mukhachev
# SPDX-License-Identifier: MIT

require "webrick"

module SysmlPublisher
  # Serve is the live preview (CLI-11): the site is published once, served
  # on a port by a WEBrick HTTP server, and republished whenever the
  # model's files change. The watcher polls the folder — no inotify, so
  # the server needs no native extension — and a republish that fails
  # keeps the published site: a preview of a broken model shows the last
  # good site, and the warnings say why (MC-19's never-fail spirit).
  class Serve
    # PollInterval is how often the watcher snapshots the model folder,
    # in seconds. Small in the tests, two seconds for a run.
    PollInterval = 2.0

    # publish is the run's publishing, a callable of no arguments: it
    # builds and writes the site (the CLI's publish). Serve calls it once
    # before serving, and again whenever the watcher sees a change; its
    # failure before anything is served fails the run, its failure after
    # keeps the published site.
    def initialize(publish:, model_dir:, out_dir:, port:, poll: PollInterval, logger: nil)
      @publish = publish
      @model_dir = model_dir
      @out_dir = out_dir
      @port = port
      @poll = poll
      @logger = logger
      @server = nil
    end

    # run publishes once and serves until stopped: Ctrl-C or SIGTERM shuts
    # the server down and the run ends well (CLI-11) — unlike the publish
    # run, whose Ctrl-C is an interrupted run that wrote nothing (CLI-7).
    # A publish that fails before anything is served fails the run.
    def run
      @publish.call
      server = WEBrick::HTTPServer.new(
        Port: @port, DocumentRoot: @out_dir,
        Logger: WEBrick::Log.new(IO::NULL), AccessLog: []
      )
      @server = server
      # The server owns the signals while it runs: stopping it is the
      # preview's normal stop, not an interruption (CLI-11, against
      # CLI-7's 130). run restores the default afterwards.
      %w[INT TERM].each { |sig| trap(sig) { server.shutdown } }
      watcher = start_watcher
      @logger&.info("preview served", address: "http://localhost:#{server.listeners[0].addr[1]}/",
                    site: @out_dir)
      server.start
    ensure
      @server = nil
      watcher&.kill
      watcher&.join
      %w[INT TERM].each { |sig| trap(sig, "DEFAULT") } if server
    end

    # stop shuts the server down; run answers soon after. The tests' way
    # to end a run without a signal.
    def stop
      @server&.shutdown
    end

    private

    # start_watcher watches the model folder for a change and republishes
    # on one. The snapshot is the one ModelFolder reads (CLI-2): the same
    # walk, so the watcher watches exactly what a publish would send.
    # Anything the watcher meets that is not a change — an error reading
    # the folder, a republish that failed — is logged as a warning, and
    # the next round tries again; the watcher thread never dies.
    def start_watcher
      Thread.new do
        last = nil
        loop do
          sleep(last ? @poll : 0)
          current = begin
            snapshot
          rescue StandardError => e
            @logger&.warn("watching the model folder failed", error: e)
            last
          end
          if last.nil?
            last = current
            next
          end
          next if current == last
          last = current
          republish
        end
      end
    end

    # republish runs the publish again. A failure keeps the published
    # site (CLI-11): it is logged, and the loop keeps watching, so fixing
    # the model republishes for real.
    def republish
      @publish.call
      @logger&.info("site republished", site: @out_dir)
    rescue DiagnosticsError => e
      e.errors.each { |d| @logger&.warn("model error", diagnostic: d) }
      @logger&.warn("republishing failed: the model has errors; the published site stays (CLI-11)",
                    errors: e.errors.length)
    rescue Error => e
      @logger&.warn("republishing failed; the published site stays (CLI-11)", error: e)
    end

    # snapshot is the watcher's state of the model folder: each model
    # file's path with its modification time and size (the size, because
    # some filesystems stamp mtimes by the second, and a file written
    # twice within one must still show).
    def snapshot
      ModelFolder.model_files(@model_dir).to_h { |p| [p, [File.mtime(p), File.size(p)]] }
    end
  end
end
