# Copyright 2026 Petr Mukhachev
# SPDX-License-Identifier: MIT

# The Connect transport for WASM Ruby (DS-5): the host's fetch — Node's
# in the extension, a browser's elsewhere — awaited synchronously from
# Ruby through the WASM JS interop. Where Net::HTTP cannot exist (no
# sockets), this is how the ConnectClient's calls ride HTTP. Connect
# bodies are JSON text both ways, so strings suffice; no binary frames.
require "js"

module SysmlPublisher
  module ConnectWasm
    # Fetch answers the transport seam ConnectRPC::Client drives: one
    # #call(TransportRequest) -> TransportResponse per call, honoring the
    # request's deadline (an AbortSignal; cancellation is not available
    # through fetch — a cancelled call expires at its deadline). Headers
    # cross as the name => [values] hash both sides speak.
    class Fetch
      def call(request)
        opts = JS.global.Object.new
        opts["method"] = request.http_method
        opts["headers"] = headers_of(request)
        opts["body"] = request.body unless request.http_method == "GET"
        ms = request.deadline&.timeout_ms
        opts["signal"] = JS.global.AbortSignal.timeout(ms) if ms
        resp = JS.global.fetch(request.url.to_s, opts).await

        status = resp["status"].to_s.to_i
        body = resp.call(:text).await.to_s
        ConnectRPC::TransportResponse.new(status:, headers: headers_in(resp), body:)
      rescue JS::Error => e
        raise ConnectRPC::Error.new(:unavailable, "HTTP transport failed: #{e.message}")
      end

      private

      # The headers the request carries, one JS object of joined values —
      # the client's headers are name => [values], fetch takes one string
      # per name.
      def headers_of(request)
        h = JS.global.Headers.new
        request.headers.each do |name, values|
          h["#{name}"] = values.join(", ")
        end
        h
      end

      # The response's head, as the gem's TransportResponse carries one:
      # lower-case name => [values], the iterator walked once.
      def headers_in(resp)
        entries = JS.global.Array.from(resp["headers"].call(:entries)).to_a
        entries.each_with_object({}) do |entry, acc|
          pair = entry.to_a
          (acc[pair[0].to_s] ||= []) << pair[1].to_s
        end
      end
    end
  end
end
