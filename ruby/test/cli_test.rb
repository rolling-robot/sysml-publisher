# Copyright 2026 Petr Mukhachev
# SPDX-License-Identifier: MIT

# The CLI: usage errors, exit codes, flag precedence (CFG-3), logging.
require_relative "test_helper"

module SysmlPublisher
  class CliTest < Minitest::Test
    def test_no_service_address_is_a_usage_error
      code, log = cli_log([])
      assert_equal CLI::ExitUsage, code
      assert_match(/no SysML service address \(CLI-9\)/, log)
    end

    def test_unknown_flag_is_a_usage_error
      code, log = cli_log(["-bogus"])
      assert_equal CLI::ExitUsage, code
      assert_match(/unknown flag/, log)
    end

    def test_unexpected_argument_is_a_usage_error
      code, _log = cli_log(["-api", "x", "extra"])
      assert_equal CLI::ExitUsage, code
    end

    def test_missing_flag_value_is_a_usage_error
      code, _log = cli_log(["-api"])
      assert_equal CLI::ExitUsage, code
    end

    def test_h_prints_usage_and_exits_ok
      # -h writes the usage to stderr and exits 0 via exit(); run in a
      # subprocess so the exit does not end the suite.
      root = File.expand_path("..", __dir__)
      out = IO.popen([RbConfig.ruby, "-Ilib", "bin/sysml-publish", "-h"], err: %i[child out], chdir: root) { |io| io.read }
      assert_match(/Usage: sysml-publish -api ADDR/, out)
    end

    def test_flags_win_over_config_file
      Dir.mktmpdir do |dir|
        cfg = File.join(dir, "sysml-publish.toml")
        File.write(cfg, "[source]\napi = \"from-file\"\n")
        cli = CLI.new
        opts, given = cli.send(:parse, ["-api", "from-flag"])
        settings = cli.send(:precedence, opts, given, Config.load(cfg, must_exist: true))
        assert_equal "from-flag", settings[:api]

        opts, given = cli.send(:parse, [])
        settings = cli.send(:precedence, opts, given, Config.load(cfg, must_exist: true))
        assert_equal "from-file", settings[:api]
      end
    end

    def test_config_file_wins_over_flag_defaults
      cli = CLI.new
      opts, given = cli.send(:parse, [])
      cfg = Config.new
      cfg.source_dir = "./configured"
      settings = cli.send(:precedence, opts, given, cfg)
      assert_equal "./configured", settings[:model]
      assert_equal "./site", settings[:out] # no site.dir: the default stays
    end

    def test_text_log_record_has_no_timestamp
      l = Log.new(StringIO.new, level: Logger::INFO, formatter: CLI::Formatters::Text)
      l.info("model loaded", files: 2)
      assert_equal %(level=INFO msg="model loaded" files=2\n), l.instance_variable_get(:@logdev).dev.string
    end

    def test_json_log_record_has_timestamp_and_level
      l = Log.new(StringIO.new, level: Logger::INFO, formatter: CLI::Formatters::Json)
      l.error("publishing failed; nothing written", error: "boom")
      rec = JSON.parse(l.instance_variable_get(:@logdev).dev.string)
      assert_equal "error", rec["level"]
      assert_equal "publishing failed; nothing written", rec["msg"]
      assert_match(/boom/, rec["error"])
      assert_match(/\A\d{4}-/, rec["time"])
    end

    def test_diagnostics_errors_log_one_record_per_error
      e = DiagnosticsError.new(["f:1:1: error: a", "f:2:1: error: b"])
      assert_equal 2, e.errors.length
      assert_match(/model has 2 error/, e.message)
    end
  end
end
