# Copyright 2026 Petr Mukhachev
# SPDX-License-Identifier: MIT

# SysmlPreview::Bridge over real HTTP: WEBrick answers the way the
# extension host's renderer bridge does (EX-10) — a POST /dot or
# /drawio of the rendering's source, an SVG on 200, the reason on
# cannot-run (503) and failed-run (500) — and the client's answers are
# the CLI's rules: a dot failure fails, a drawio failure is nil, the
# source listing it is (MC-21).
require_relative "test_helper"

require "webrick"
require "net/http"

require_relative "../editors/vscode/ruby/bridge"

module SysmlPublisher
  class BridgeTest < Minitest::Test
    # The stub bridge: the status a test's case asks for carries the
    # reason a program would have written.
    def start_server(status, body)
      @server = WEBrick::HTTPServer.new(Port: 0, Logger: WEBrick::Log.new(File::NULL),
                                        AccessLog: [], DoNotReverseLookup: true)
      @server.mount_proc("/") do |req, res|
        res.status = status
        res["content-type"] = "text/plain; charset=utf-8"
        res.body = body
      end
      port = @server[:Port]
      @thread = Thread.new { @server.start }
      # The server is listening when the port answers: WEBrick's start
      # is asynchronous, and a stop or a post racing it hangs on the
      # thread — the client's ECONNREFUSED would be a flake of the
      # stub, not of the code the test pins.
      deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 5
      loop do
        begin
          TCPSocket.new("127.0.0.1", port).close
          break
        rescue Errno::ECONNREFUSED, Errno::EAGAIN, Errno::EINTR
          raise "the stub bridge server never started" if Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline

          sleep 0.01
        end
      end
      "http://127.0.0.1:#{port}"
    end

    def stop_server
      @server&.shutdown
      @thread&.join
    ensure
      @server = nil
      @thread = nil
    end
    alias cleanup stop_server

    # A diagram the bridge's dot laid out.
    def test_dot_layout
      address = start_server(200, "<svg>stub dot</svg>")
      svg = SysmlPreview::Bridge.new(address).layout_dot("digraph {}")
      assert_equal "<svg>stub dot</svg>", svg
    ensure
      stop_server
    end

    # A dot layout that cannot run fails the macro with the bridge's
    # reason — the program's last stderr line or the cannot-run note.
    def test_dot_failure_fails
      address = start_server(503, "cannot run dot: No such file or directory")
      err = assert_raises(Error) do
        SysmlPreview::Bridge.new(address).layout_dot("digraph {}")
      end
      assert_equal "cannot run dot: No such file or directory", err.message
    ensure
      stop_server
    end

    # A drawio export that cannot run or fails is nil: the rendering is
    # the source it is, no failure (MC-21) — a 503 and a 500 both.
    def test_drawio_failure_is_nil
      [503, 500].each do |status|
        address = start_server(status, "drawio: boom")
        assert_nil SysmlPreview::Bridge.new(address).export_drawio("<mxfile/>"),
                   "a #{status} drawio export is nil"
        stop_server
      end
    end

    # A refused answer under the WASM constant set: the engine loads no
    # socket, so SocketError does not exist in its VM — and Ruby resolves
    # a rescue list's constants at match time, so naming it turned every
    # non-200 answer into `uninitialized constant ... SocketError`,
    # masking the bridge's message. The message passes through now.
    def test_a_refused_answer_without_socket
      address = start_server(500, 'dot: Error: Layout type: "neato" not recognized')
      saved = Object.const_defined?(:SocketError) ? Object.const_get(:SocketError) : nil
      Object.send(:remove_const, :SocketError) if saved
      err = assert_raises(Error) do
        SysmlPreview::Bridge.new(address).layout_dot("digraph {}")
      end
      assert_equal 'dot: Error: Layout type: "neato" not recognized', err.message
    ensure
      Object.const_set(:SocketError, saved) if saved
      stop_server
    end

    # An empty answer is no SVG: the dot layout fails, the drawio export
    # falls back to its source.
    def test_an_empty_answer_is_no_svg
      address = start_server(200, "")
      err = assert_raises(Error) do
        SysmlPreview::Bridge.new(address).layout_dot("digraph {}")
      end
      assert_equal "the renderer bridge answered 200", err.message

      assert_nil SysmlPreview::Bridge.new(address).export_drawio("<mxfile/>")
    ensure
      stop_server
    end

    # A bridge nothing answers — the extension stopped, say — is a
    # failure naming the bridge; the drawio export falls back to its
    # source (MC-21), the way a machine without draw.io does.
    def test_an_unreachable_bridge
      # port 0 picked by the kernel, never bound: nothing answers it.
      address = start_server(200, "<svg/>")
      port = URI.parse(address).port
      stop_server

      err = assert_raises(Error) do
        SysmlPreview::Bridge.new(address).layout_dot("digraph {}")
      end
      assert err.message.start_with?("the renderer bridge is unreachable"), err.message

      assert_nil SysmlPreview::Bridge.new("http://127.0.0.1:#{port}").export_drawio("<mxfile/>")
    end
  end
end
