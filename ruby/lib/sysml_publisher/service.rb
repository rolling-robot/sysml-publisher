# Copyright 2026 Petr Mukhachev
# SPDX-License-Identifier: MIT

require "fileutils"
require "open3"
require "socket"
require "timeout"

module SysmlPublisher
  # Service starts a local SysML v2 service for a run: the CLI's -api local
  # (CLI-9) and the tests' service helper both come here. It finds a
  # sysml-grpc on PATH, or builds one from the OpenSysML checkout
  # ($OPENSYSML_DIR, default ../sysmlv2/OpenSysML beside this project), runs
  # it with `-port 0 -report-address -health-port 0`, and answers the
  # address it reports — after a probe, so a service that starts but cannot
  # serve fails here, with its stderr beside the message.
  module Service
    module_function

    # start starts a local sysml-grpc and answers the address to dial and
    # how to stop it. The service is killed with this process on Linux
    # (Process.daemon children die with the parent's session only if
    # signalled; the stop lambda is the reliable shutdown, and at_exit
    # registers it).
    def start
      bin = service_binary
      address, stop = serve(bin)
      begin
        probe(address)
      rescue StandardError
        stop.call
        raise
      end
      [address, stop]
    end

    # service_binary finds a sysml-grpc on PATH, or builds one from the
    # OpenSysML checkout into the cache dir, whose single binary every run
    # overwrites (the first run pays for the build, the rest only for a
    # cache check). The build writes a temporary file in the same directory
    # and renames it, so two processes building at once never hand out a
    # half-written binary, and the directory never grows.
    def service_binary
      if (p = which_sysml_grpc)
        return p
      end
      dir = checkout
      cache = File.join(cache_dir, "sysml-publish")
      FileUtils.mkdir_p(cache)
      bin = File.join(cache, "sysml-grpc")
      tmp = File.join(cache, "sysml-grpc-#{Process.pid}-#{rand(1 << 30)}")
      _out, stderr, status = Open3.capture3("go", "build", "-o", tmp, "./cmd/sysml-grpc", chdir: dir)
      unless status.success?
        File.delete(tmp) if File.exist?(tmp)
        raise Error, "no sysml-grpc on PATH, and building one from #{dir} failed: #{one_line(stderr)}"
      end
      File.rename(tmp, bin)
      bin
    end

    def which_sysml_grpc
      ext = File.extname("sysml-grpc")
      ENV["PATH"].split(File::PATH_SEPARATOR).each do |d|
        p = File.join(d, "sysml-grpc")
        return p if File.file?(p) && File.executable?(p)
      end
      nil
    end

    # checkout is where OpenSysML lives: $OPENSYSML_DIR, else
    # ../sysmlv2/OpenSysML beside this project, found from this file's own
    # path, not the working directory the run may have changed.
    def checkout
      d = ENV["OPENSYSML_DIR"]
      return d unless d.nil? || d.empty?

      # This file sits in ruby/lib/sysml_publisher; the project root is
      # three up, and OpenSysML sits beside it.
      repo = File.expand_path("../..", __dir__) # ruby/
      project = File.expand_path("..", repo)    # the project root
      File.join(File.dirname(project), "sysmlv2", "OpenSysML")
    end

    def cache_dir
      require "tmpdir"
      ENV.fetch("XDG_CACHE_HOME", File.join(Dir.home, ".cache"))
    end

    # serve runs bin with a kernel-chosen port and returns the address it
    # reports on stdout, and how to stop it. The service's log goes to
    # its own pipe: only the address line is read here.
    def serve(bin)
      r, w = IO.pipe
      er, ew = IO.pipe
      cmd = [bin, "-port", "0", "-report-address", "-health-port", "0"]
      pid = Process.spawn(*cmd, out: w, err: ew)
      w.close
      ew.close
      address = nil
      begin
        Timeout.timeout(120) do
          address = r.gets&.strip
        end
      rescue Timeout::Error
        Process.kill("KILL", pid) rescue nil
        Process.wait(pid) rescue nil
        raise Error, "#{bin} printed no address within 2m; stderr: #{one_line(er.read || "")}"
      end
      if address.nil? || address.empty?
        Process.wait(pid) rescue nil
        r.close
        er.close
        raise Error, "#{bin} printed no address"
      end
      # The log is kept reading so the service never blocks writing it;
      # the stop lambda closes both pipes and waits for the process.
      log_thread = Thread.new do
        er.read
      rescue StandardError
        nil
      end
      stop = lambda do
        Process.kill("TERM", pid) rescue nil
        begin
          Timeout.timeout(5) { Process.wait(pid) }
        rescue Timeout::Error
          Process.kill("KILL", pid) rescue nil
          Process.wait(pid) rescue nil
        end
        r.close unless r.closed?
        er.close unless er.closed?
        log_thread.join(0.1) rescue nil
      end
      [address, stop]
    end

    # probe dials the service and asks what it serves, so the run's first
    # failure reads as "the service is broken", not as every read failing
    # on a refused call.
    def probe(address)
      client = Client.new(address)
      begin
        client.server_info
      rescue StandardError => e
        raise Error, "the service at #{address} answers nothing: #{e.message}"
      ensure
        client.close
      end
    end

    def one_line(s)
      s.split.join(" ")
    end
  end
end
