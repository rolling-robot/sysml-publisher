# Copyright 2026 Petr Mukhachev
# SPDX-License-Identifier: MIT

# The live preview (CLI-11): publish once, serve the site on a port,
# republish when the model's files change; a failed republish keeps the
# published site. Through the real stack: the models are parsed by a real
# sysml-grpc service, the pages are rendered by the real Asciidoctor, and
# the pages are fetched over real HTTP.
require_relative "test_helper"
require "net/http"
require "socket"
require "timeout"

module SysmlPublisher
  class ServeTest < Minitest::Test
    def test_serves_the_published_site
      # CLI-11: -serve publishes once and serves what was written.
      Dir.mktmpdir do |dir|
        model, out = prepare(dir, "First body.")
        port = free_port
        serve = Serve.new(publish: pub(model, out), model_dir: model, out_dir: out,
                          port:, poll: 0.2)
        th = Thread.new { serve.run }
        begin
          # The landing page answers at /; the page's own content is on
          # the element's page (PT-1).
          assert_includes wait_until { get_body(port, "/") }, "Model documentation"
          assert_includes wait_until { get_body(port, "/M/pd/") }, "First body."
          # The site's assets are served from the same folder.
          assert_includes wait_until { get_body(port, "/assets/layout.css") }, "layout"
        ensure
          serve.stop
          th.join(10)
        end
      end
    end

    def test_republishes_when_the_model_changes
      # CLI-11: a changed model file republishes, and the served page
      # shows the new text.
      Dir.mktmpdir do |dir|
        model, out = prepare(dir, "First body.")
        port = free_port
        serve = Serve.new(publish: pub(model, out), model_dir: model, out_dir: out,
                          port:, poll: 0.2)
        th = Thread.new { serve.run }
        begin
          wait_until { get_body(port, "/") }
          wait_until { get_body(port, "/M/pd/") }
          write_model(model, "Second body.")
          wait_until { assert_includes get_body(port, "/M/pd/"), "Second body." }
        ensure
          serve.stop
          th.join(10)
        end
      end
    end

    def test_a_failed_republish_keeps_the_published_site
      # CLI-11: a model with errors cannot be published; the published
      # site stays and the server keeps serving it.
      Dir.mktmpdir do |dir|
        model, out = prepare(dir, "First body.")
        port = free_port
        serve = Serve.new(publish: pub(model, out), model_dir: model, out_dir: out,
                          port:, poll: 0.2)
        th = Thread.new { serve.run }
        begin
          wait_until { get_body(port, "/") }
          wait_until { get_body(port, "/M/pd/") }
          write_model(model, "part def { /* a model with errors */")
          sleep(0.8) # longer than the watcher's poll: a republish happens
          assert_includes get_body(port, "/M/pd/"), "First body."
        ensure
          serve.stop
          th.join(10)
        end
      end
    end

    def test_a_failed_first_publish_fails_the_run
      # CLI-11: before anything is served, a failing publish is a failing
      # run, like any publish run (ER-2) — Serve raises, the CLI logs it,
      # and nothing is written.
      Dir.mktmpdir do |dir|
        model, out = prepare(dir, "part def { /* a model with errors */")
        serve = Serve.new(publish: pub(model, out), model_dir: model, out_dir: out,
                          port: free_port, poll: 0.2)
        assert_raises(DiagnosticsError) { serve.run }
        refute(File.exist?(File.join(out, "index.html")))
      end
    end

    def test_serve_runs_through_the_cli
      # CLI-11 wired into the CLI: the subprocess publishes, serves, and
      # republishes; SIGTERM stops it, and the run ends well (exit 0) —
      # not an interrupted run's 130 (CLI-7), because the server owns the
      # signals while it runs.
      Dir.mktmpdir do |dir|
        model, out = prepare(dir, "First body.")
        port = free_port
        log = File.join(dir, "serve.log")
        err = File.open(log, "w")
        pid = IO.popen(
          [RbConfig.ruby, "-Ilib", "bin/sysml-publish", "-api", Servicetest.api,
           "-model", model, "-out", out, "-serve", port.to_s],
          err: err, chdir: File.expand_path("..", __dir__)
        ).pid
        err.close
        begin
          deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 60
          wait_until(deadline: -> { deadline }) do
            assert_includes get_body(port, "/M/pd/"), "First body."
          end
          # CLI-11: with no baseURL in the config, the preview's pages
          # carry canonical links pointing at the preview itself.
          wait_until(deadline: -> { deadline }) do
            assert_includes get_body(port, "/M/pd/"),
                            %(<link rel="canonical" href="http://localhost:#{port}/M/pd/">)
          end
          write_model(model, "Second body.")
          wait_until(deadline: -> { deadline }) do
            assert_includes get_body(port, "/M/pd/"), "Second body."
          end
        ensure
          Process.kill("TERM", pid) rescue nil
          begin
            Timeout.timeout(10) { Process.wait(pid) }
          rescue Timeout::Error
            # A child that will not stop is killed, like a service is.
            Process.kill("KILL", pid) rescue nil
            Process.wait(pid) rescue nil
          end
        end
        text = File.read(log)
        assert_match(/preview served/, text)
        assert_match(/site republished/, text)
        assert_equal(0, $?.exitstatus)
      end
    end

    private

    # prepare writes the test's model — one part whose representation says
    # the given body — and names the site folder. The model lives in a
    # temp folder the test mutates; the committed fixtures are never
    # written to.
    def prepare(dir, body)
      model = File.join(dir, "model")
      out = File.join(dir, "site")
      Dir.mkdir(model)
      write_model(model, body)
      [model, out]
    end

    def write_model(model, body)
      File.write(File.join(model, "m.sysml"), <<~SYSML)
        package M {
            part def pd {
                rep language "adoc"
                    /*
                    == The page

                    #{body}
                    */
            }
        }
      SYSML
    end

    # pub is the publish Serve runs: the CLI's own pipeline (§4), through
    # the real service. The model it loads is closed when the publish is
    # done: the service holds the model, not this run.
    def pub(model, out)
      lambda do
        m = ModelFolder.new(dir: model, api: Servicetest.api).load
        begin
          t = Tree.build(model: m)
          s = Site.render(tree: t, views: Views::InProcess.new(model: m, dot: "dot"),
                          options: Site::Options.new(title: "", base_url: ""))
          s.write(out)
        ensure
          m.close
        end
      end
    end

    # free_port is a port the kernel is not using now. There is a race
    # between closing the probe socket and WEBrick binding it; in the
    # tests' environment it does not bite.
    def free_port
      s = TCPServer.new("127.0.0.1", 0)
      port = s.addr[1]
      s.close
      port
    end

    def get_body(port, path)
      Net::HTTP.get(URI("http://127.0.0.1:#{port}#{path}"))
    end

    # wait_until runs the block until it does not raise — an assertion
    # that fails, or a fetch refused while the server is still coming up.
    # deadline, given as a callable, caps the retrying; a Serve poll of
    # 0.2 s answers well inside the default ten seconds.
    def wait_until(seconds: 10, deadline: nil)
      cap = deadline || -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) + seconds }
      begin
        yield
      rescue StandardError, Minitest::Assertion
        raise if Process.clock_gettime(Process::CLOCK_MONOTONIC) >= cap.call

        sleep(0.05)
        retry
      end
    end
  end
end
