# Copyright 2026 Petr Mukhachev
# SPDX-License-Identifier: MIT

# Servicetest answers the suite's address of a SysML service (§8): the
# one SYSML_PUBLISH_TEST_API names, else a sysml-grpc this process starts
# — from PATH, or built from the OpenSysML checkout — the logic the CLI's
# -api local runs. One service per test process, killed with it. Nothing
# to obtain: the test skips, and the skip names the reason, so a CI run
# without a service is visible, not silent.
module Servicetest
  module_function

  def api
    @@api ||=
      if (given = ENV["SYSML_PUBLISH_TEST_API"])
        probe(given)
        given
      else
        address, stop = SysmlPublisher::Service.start
        Minitest.after_run { stop.call }
        address
      end
  end

  def probe(address)
    c = SysmlPublisher::Client.new(address)
    begin
      c.server_info
    rescue StandardError => e
      raise Error, "the service at #{address} answers nothing: #{e.message}"
    ensure
      c.close
    end
  end

  class Error < StandardError; end
end
