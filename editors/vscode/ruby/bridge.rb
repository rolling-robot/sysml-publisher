# Copyright 2026 Petr Mukhachev
# SPDX-License-Identifier: MIT

# The bridge client (EX-10): the WASM engine's procs for the two
# program renders — the extension host's renderer bridge runs dot and
# draw.io's export where the engine cannot (no fork, no exec). The
# client posts the rendering's source and reads the SVG back, over the
# same transport the ConnectClient dials the service through: a fetch
# under WASM (ConnectWasm::Fetch), Net::HTTP elsewhere — an explicit
# transport wins, which is how the tests drive one.
#
# The bridge's answers are the CLI's rules (MC-21): a dot layout that
# fails fails the macro with the bridge's reason; a drawio export that
# fails or cannot run is nil, which leaves the drawio rendering the
# source it is — the listing is the rendering either way.
module SysmlPreview
  class Bridge
    # address is the bridge's address, a bare host:port or a full
    # http(s) URL. transport is the HTTP transport the posts ride: the
    # platform's default when not given.
    def initialize(address, transport: nil)
      @base = address.start_with?("http://", "https://") ? address : "http://#{address}"
      @transport = transport
    end

    # layout_dot lays DOT out as SVG with the bridge's dot: the source
    # posted to /dot, the SVG the answer. A bridge or program failure
    # raises with its reason — the macro's message (MC-19).
    def layout_dot(dot_text)
      post("/dot", dot_text)
    end

    # export_drawio draws a draw.io rendering as SVG with the bridge's
    # draw.io export: the XML posted to /drawio, the SVG the answer. nil
    # when the export cannot run or fails: the rendering is shown as the
    # source it is, and a draw.io the machine lacks is no failure
    # (MC-21).
    def export_drawio(xml)
      post("/drawio", xml)
    rescue SysmlPublisher::Error
      nil
    end

    private

    def post(path, body)
      resp = transport.call(
        ConnectRPC::TransportRequest.new(url: URI("#{@base}#{path}"), http_method: "POST",
                                         headers: { "content-type" => ["text/plain"] },
                                         body: body,
                                         response_limit: ConnectRPC::Protocol::DEFAULT_LIMIT)
      )
      return resp.body if resp.status == 200 && !resp.body.empty?

      raise SysmlPublisher::Error, resp.body.empty? ? "the renderer bridge answered #{resp.status}" : resp.body
    rescue ConnectRPC::Error, SystemCallError, IOError => e
      # The transport's refusal: a fetch carries its own ConnectRPC::Error
      # (ConnectWasm::Fetch), Net::HTTP a SystemCallError — the reason
      # either way is that nothing answers the bridge. No SocketError
      # here: the WASM engine loads no socket, the constant does not
      # exist in its VM, and Ruby resolves a rescue list's constants at
      # match time — an undefined one would turn every refused answer
      # into a NameError that masks the bridge's message.
      raise SysmlPublisher::Error, "the renderer bridge is unreachable: #{e.message}"
    end

    # transport is the picked HTTP transport, held so one is not picked
    # per post (ConnectTransport.default's pick is the platform's).
    def transport
      @transport ||= SysmlPublisher::ConnectTransport.default
    end
  end
end
