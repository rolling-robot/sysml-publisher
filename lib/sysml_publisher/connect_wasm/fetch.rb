# Copyright 2026 Petr Mukhachev
# SPDX-License-Identifier: MIT

# The Connect transport for WASM Ruby (DS-5): the host's fetch — Node's
# in the extension, a browser's elsewhere — awaited synchronously from
# Ruby through the WASM JS interop. Where Net::HTTP cannot exist (no
# sockets), this is how the ConnectClient's calls ride HTTP. Connect
# bodies are JSON text both ways, so strings suffice; no binary frames.
#
# Interop rules this transport was proven against (@ruby/3.4-wasm-wasi
# under Node 26, the W1 harness): awaits need the eval to run under
# RubyVM#evalAsync (the WASM pipeline's entry is one); JS constructors
# are reachable through JS.eval ("return new Headers()"), never .new;
# property values cross the boundary as strings, numbers and bools, so
# the options object is built as one JSON document in Ruby and parsed in
# JS through a globalThis bridge; a response's fields are read by
# property (status) and by calling its methods (text, entries) with
# await on the promises.
require "json"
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
        JS.global["rbConnectFetchOptions"] = JSON.generate(
          method: request.http_method,
          headers: request.headers.transform_values { |values| values.join(", ") },
          body: request.http_method == "GET" ? nil : request.body
        )
        opts = JS.eval("return JSON.parse(globalThis.rbConnectFetchOptions)")
        if (ms = request.deadline&.timeout_ms)
          opts["signal"] = JS.eval("return AbortSignal.timeout(#{ms})")
        end
        resp = JS.global.fetch(request.url.to_s, opts).await
        ConnectRPC::TransportResponse.new(
          status: resp["status"].to_s.to_i,
          headers: headers_in(resp),
          body: resp.call(:text).await.to_s
        )
      rescue JS::Error => e
        raise ConnectRPC::Error.new(:unavailable, "HTTP transport failed: #{e.message}")
      end

      private

      # The response's head, as the gem's TransportResponse carries one:
      # lower-case name => [values], the entries iterator walked once.
      def headers_in(resp)
        entries = resp["headers"].call(:entries)
        headers = {}
        loop do
          next_item = entries.call(:next)
          break if next_item["done"].to_s == "true"

          pair = next_item["value"].to_a
          (headers[pair[0].to_s] ||= []) << pair[1].to_s
        end
        headers
      end
    end
  end
end
