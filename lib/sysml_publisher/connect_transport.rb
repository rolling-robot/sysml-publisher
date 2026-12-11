# Copyright 2026 Petr Mukhachev
# SPDX-License-Identifier: MIT

module SysmlPublisher
  # ConnectTransport is the HTTP transport a ConnectClient's calls ride,
  # picked by the platform: Net::HTTP over CRuby (the gem's transport,
  # required only there — WASM Ruby has no sockets, so net/http cannot
  # load); the fetch transport where Net::HTTP cannot exist (DS-5's
  # reason for Connect). An explicit transport wins, which is how the
  # extension's WASM pipeline and the tests choose one.
  module ConnectTransport
    module_function

    def default
      if wasm?
        require_relative "connect_wasm/fetch"
        ConnectWasm::Fetch.new
      else
        require "connectrpc/transports/net_http"
        ConnectRPC::Transports::NetHTTP.new
      end
    end

    def wasm?
      RUBY_ENGINE == "wasm" || RUBY_PLATFORM.include?("wasm")
    end
  end
end
