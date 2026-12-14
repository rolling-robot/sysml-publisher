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

    # CLI-12: the launcher runs from any working directory — it finds
    # the gems it is checked out with by itself, so an editor's preview
    # can run it with the user's workspace as its cwd. -h needs no
    # service and exits before any of it.
    def test_the_launcher_runs_from_a_foreign_working_directory
      root = File.expand_path("..", __dir__)
      Dir.mktmpdir do |elsewhere|
        IO.popen([File.join(root, "bin/sysml-publish"), "-h"], err: %i[child out], chdir: elsewhere) do |io|
          out = io.read
          assert_match(/Usage: sysml-publish -api ADDR/, out)
        end
        assert_equal 0, $?.exitstatus
      end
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

    # The flags' written form carries hyphens (-log-format); their keys
    # carry underscores. A hyphenated flag must parse like its key's
    # spelling — the extension spawns the run with -log-format json
    # (CLI-6).
    def test_hyphenated_flags_parse
      cli = CLI.new
      opts, given = cli.send(:parse, ["-api", "local", "-log-format", "json"])
      assert_equal "local", opts[:api]
      assert_equal "json", opts[:log_format]
      assert given[:log_format]
      # the = form, and another hyphenated name
      opts, = cli.send(:parse, ["-log-format=text", "-serve", "8080"])
      assert_equal "text", opts[:log_format]
      assert_equal 8080, opts[:serve]
    end

    # CLI-6: -log-format json makes every record JSON — the form a host
    # parses (the extension's diagnostics). The formatter itself is
    # pinned in test_log_records; this is the flag, end to end.
    def test_log_format_json
      dir = File.join(FIXTURES, "undocumented")
      skip("the fixture undocumented is not there") unless Dir.exist?(dir)
      Dir.mktmpdir do |tmp|
        out = File.join(tmp, "site")
        code, log = cli_log(["-api", Servicetest.api, "-model", dir, "-out", out, "-log-format", "json"])
        assert_equal CLI::ExitOK, code
        records = log.lines.filter_map { |l| JSON.parse(l) rescue nil }
        assert records.any?, "every line of a JSON run is a record"
        assert(records.all? { |r| r["level"] && r["msg"] }, "records carry level and msg")
        assert(records.any? { |r| r["msg"] == "site published" })
      end
    end

    def test_config_file_wins_over_flag_defaults      cli = CLI.new
      opts, given = cli.send(:parse, [])
      cfg = Config.new
      cfg.source_dir = "./configured"
      settings = cli.send(:precedence, opts, given, cfg)
      assert_equal "./configured", settings[:model]
      assert_equal "./site", settings[:out] # no site.dir: the default stays

      # with no file and no flags, the defaults (CLI-2, CLI-3)
      settings = cli.send(:precedence, opts, given, Config.new)
      assert_equal "./model", settings[:model]
      assert_equal "./site", settings[:out]

      # CFG-7: macros.file from the file (a string or an array), the
      # flags winning over it (CFG-3)
      cfg = Config.new
      cfg.macros_files = ["./configured.rb", "./other.rb"]
      settings = cli.send(:precedence, opts, given, cfg)
      assert_equal ["./configured.rb", "./other.rb"], settings[:macros]

      # -macros may be given several times (CLI-10), in order, and the
      # flags replace the file's entry
      opts2, given2 = cli.send(:parse, ["-macros", "./a.rb", "-macros", "./b.rb"])
      settings = cli.send(:precedence, opts2, given2, cfg)
      assert_equal ["./a.rb", "./b.rb"], settings[:macros]

      # with no file and no flags, no macros files
      settings = cli.send(:precedence, opts, given, Config.new)
      assert_empty settings[:macros]
    end

    def test_serve_port_must_be_an_integer_between_1_and_65535
      # CLI-11: the port names the port the preview is reached on; not a
      # number, or out of range (0 lets the kernel choose — the flag does
      # not), is a usage error.
      ["http", "", "80.5"].each do |bad|
        code, log = cli_log(["-api", "x", "-serve", bad])
        assert_equal CLI::ExitUsage, code
        assert_match(/-serve needs a port between 1 and 65535/, log)
      end
      ["0", "65536", "-1"].each do |bad|
        code, _log = cli_log(["-api", "x", "-serve", bad])
        assert_equal CLI::ExitUsage, code
      end
      # a well-formed one parses as the port, given or not
      opts, given = CLI.new.send(:parse, ["-serve", "8080"])
      assert_equal 8080, opts[:serve]
      assert given[:serve]
      opts, given = CLI.new.send(:parse, [])
      assert_nil opts[:serve]
      refute given[:serve]
    end

    def test_text_log_record_has_no_timestamp
      l = Log.new(StringIO.new, level: Logger::INFO, formatter: SysmlPublisher::Formatters::Text)
      l.info("model loaded", files: 2)
      assert_equal %(level=INFO msg="model loaded" files=2\n), l.instance_variable_get(:@logdev).dev.string
    end

    def test_json_log_record_has_timestamp_and_level
      l = Log.new(StringIO.new, level: Logger::INFO, formatter: SysmlPublisher::Formatters::Json)
      l.error("publishing failed; nothing written", error: "boom", errors: 2, site: nil)
      rec = JSON.parse(l.instance_variable_get(:@logdev).dev.string)
      assert_equal "error", rec["level"]
      assert_equal "publishing failed; nothing written", rec["msg"]
      # A string keyword's value is the string itself, not its inspect —
      # a diagnostic's "file:line" must survive a consumer matching on
      # it (CLI-6).
      assert_equal "boom", rec["error"]
      assert_equal 2, rec["errors"]
      assert_nil rec["site"]
      assert_match(/\A\d{4}-/, rec["time"])
    end

    def test_diagnostics_errors_log_one_record_per_error
      e = DiagnosticsError.new(["f:1:1: error: a", "f:2:1: error: b"])
      assert_equal 2, e.errors.length
      assert_match(/model has 2 error/, e.message)
    end

    # CFG-2, CFG-5: a config-file problem is a usage error (exit 2),
    # naming the offending key or value.
    def test_config_file_errors_are_usage_errors
      Dir.mktmpdir do |dir|
        cfg = File.join(dir, "sysml-publish.toml")
        File.write(cfg, "[source]\napi = \"a\"\n[site]\nunknown = \"x\"\n")
        code, log = cli_log(["-api", "x", "-config", cfg])
        assert_equal CLI::ExitUsage, code
        assert_match(/unknown key "site\.unknown"/, log)

        File.write(cfg, "[source]\napi = \"a\"\n[site]\nbaseURL = \"/not/absolute\"\n")
        code, log = cli_log(["-config", cfg])
        assert_equal CLI::ExitUsage, code
        assert_match(/site\.baseURL .* is not an absolute URL/, log)

        code, log = cli_log(["-config", File.join(dir, "missing.toml")])
        assert_equal CLI::ExitUsage, code
        assert_match(/no such file/, log)
      end
    end

    # The tests' load stub: ModelFolder#load is intercepted per test by
    # $cli_load_mode — :raise simulates a Ctrl-C mid-load (the run's own
    # wiring otherwise), :hang sleeps long enough for a signal to arrive
    # mid-run. nil (every other test) calls the real load.
    $cli_load_mode = nil
    LOAD_STUB = Module.new do
      def load
        case $cli_load_mode
        when :raise then raise Interrupt, "simulated Ctrl-C"
        when :hang then sleep 2
        end
        super
      end
    end
    ModelFolder.prepend(LOAD_STUB)

    # CLI-7: interrupting the run stops it, writes nothing, and exits 130.
    def test_interrupted_run_writes_nothing
      Dir.mktmpdir do |dir|
        out = File.join(dir, "site")
        $cli_load_mode = :raise
        code, log = cli_log(["-api", "localhost:1", "-model", "whatever", "-out", out])
        assert_equal CLI::ExitInterrupted, code
        assert_match(/interrupted; nothing written/, log)
        refute File.exist?(out), "the site folder was created after an interrupted run"
      ensure
        $cli_load_mode = nil
      end
    end

    # CLI-7: SIGTERM cancels the run like Ctrl-C does: exit 130, nothing
    # written. The signal is delivered to this process from a thread while
    # the run is mid-load; the trap CLI.run installs raises Interrupt at
    # the next Ruby checkpoint, the sleep's.
    def test_sigterm_exits_130_and_writes_nothing
      Dir.mktmpdir do |dir|
        out = File.join(dir, "site")
        $cli_load_mode = :hang
        thread = Thread.new do
          sleep 0.2
          Process.kill("TERM", Process.pid)
        end
        code, log = cli_log(["-api", "localhost:1", "-model", "whatever", "-out", out])
        thread.join
        assert_equal CLI::ExitInterrupted, code
        assert_match(/interrupted; nothing written/, log)
        refute File.exist?(out), "the site folder was created after an interrupted run"
      ensure
        $cli_load_mode = nil
      end
    end

    # ER-3: a model folder with no model files is a nonzero exit; nothing
    # is written.
    def test_no_model_files_is_a_failure
      Dir.mktmpdir do |dir|
        out = File.join(dir, "site")
        code, log = cli_log(["-api", "localhost:1", "-model", dir, "-out", out])
        assert_equal CLI::ExitFailure, code
        assert_match(/no model files/, log)
        refute File.exist?(out)
      end
    end

    # ER-1: a service that cannot be reached is a failure naming the
    # address; nothing is written.
    def test_unreachable_service_fails_with_its_address
      Dir.mktmpdir do |dir|
        File.write(File.join(dir, "m.sysml"), "package P {\n}\n")
        out = File.join(dir, "site")
        code, log = cli_log(["-api", "localhost:1", "-model", dir, "-out", out])
        assert_equal CLI::ExitFailure, code
        assert_match(/localhost:1/, log)
        refute File.exist?(out)
      end
    end

    # ER-4: a model with no documented elements warns, exits 0, and writes
    # only the landing page and its assets; the summary reports zero pages
    # and no page is reported written (CLI-5).
    def test_model_without_representations_writes_landing_page_only
      dir = File.join(FIXTURES, "undocumented")
      skip("the fixture undocumented is not there") unless Dir.exist?(dir)
      Dir.mktmpdir do |tmp|
        out = File.join(tmp, "site")
        code, log = cli_log(["-api", Servicetest.api, "-model", dir, "-out", out])
        assert_equal CLI::ExitOK, code
        assert_match(/no element has an AsciiDoc representation; writing the landing page only/, log)
        refute_match(/msg="page written"/, log)
        assert_match(/msg="site published" pages=0/, log)
        files = Dir.glob(File.join(out, "**", "*"), File::FNM_DOTMATCH)
                   .select { |p| File.file?(p) }.map { |p| p.delete_prefix("#{out}/") }.sort
        assert_equal [".sysml-publish", "assets/asciidoctor.css", "assets/layout.css",
                      "assets/sidebar.js", "assets/sort.js", "index.html", "site.json"], files
      end
    end

    # CLI-6: -v adds debug records, each stage's with its duration;
    # without -v there are none.
    def test_v_logs_debug_stage_records
      dir = File.join(FIXTURES, "undocumented")
      skip("the fixture undocumented is not there") unless Dir.exist?(dir)
      Dir.mktmpdir do |tmp|
        out = File.join(tmp, "site")
        code, log = cli_log(["-api", Servicetest.api, "-model", dir, "-out", out, "-v"])
        assert_equal CLI::ExitOK, code
        assert_match(/level=DEBUG msg="model loaded".*duration=/, log)
        assert_match(/level=DEBUG msg="pages rendered"/, log)

        code, log = cli_log(["-api", Servicetest.api, "-model", dir, "-out", out])
        assert_equal CLI::ExitOK, code
        refute_match(/level=DEBUG/, log)
      end
    end

    # CLI-6: Asciidoctor's own messages about a representation are log
    # records at their severity, naming the page's element and the model
    # file and line they are about (the fixture's // notes give the two
    # expected records, on the pages of pd and of u : pd).
    def test_asciidoc_messages_are_log_records
      dir = File.join(FIXTURES, "asciidoc-messages")
      skip("the fixture asciidoc-messages is not there") unless Dir.exist?(dir)
      Dir.mktmpdir do |tmp|
        out = File.join(tmp, "site")
        code, log = cli_log(["-api", Servicetest.api, "-model", dir, "-out", out])
        assert_equal CLI::ExitOK, code
        file = File.join(dir, "messages.sysml")
        assert_match(
          %r{level=WARN msg="asciidoc: section title out of sequence.*" element="M::pd" location="#{Regexp.escape(file)}:26"},
          log)
        assert_match(/element="M::u" location=/, log)
      end
    end

    # CLI-6: Asciidoctor logs many messages in block form — the message is
    # the block's value, and message and progname arrive nil — so the log
    # handler must take the block. Without it, every block-form record was
    # logged as an empty "asciidoc: " line, text and location lost. The
    # fixture's drop page carries a line referencing a missing attribute
    # with attribute-missing drop-line, which Asciidoctor logs in block form.
    def test_block_form_asciidoc_messages_keep_their_text
      dir = File.join(FIXTURES, "asciidoc-messages")
      skip("the fixture asciidoc-messages is not there") unless Dir.exist?(dir)
      Dir.mktmpdir do |tmp|
        out = File.join(tmp, "site")
        code, log = cli_log(["-api", Servicetest.api, "-model", dir, "-out", out])
        assert_equal CLI::ExitOK, code
        # no location: the message is a plain String, without a
        # source_location, so the record names only the page's element
        assert_match(
          %r{level=INFO msg="asciidoc: dropping line containing reference to missing attribute: no-such-attribute" element="M::drop"},
          log)
        # no empty record anywhere in the log
        refute_match(/msg="asciidoc: "/, log)
      end
    end

    # CLI-6: the run's final record carries the read layer's totals (DS-4):
    # the model's queries, element reads and cache hits across the whole
    # run — the tree stage's and the macros' reads together — so a run
    # slowed by the service shows in it.
    def test_site_published_carries_the_read_totals
      dir = File.join(FIXTURES, "asciidoc-messages")
      skip("the fixture asciidoc-messages is not there") unless Dir.exist?(dir)
      Dir.mktmpdir do |tmp|
        out = File.join(tmp, "site")
        code, log = cli_log(["-api", Servicetest.api, "-model", dir, "-out", out])
        assert_equal CLI::ExitOK, code
        rec = log.lines.grep(/msg="site published"/).join
        assert_match(%r{pages=\d+ landing=}, rec)
        assert_match(/\A.* queries=\d+ element_reads=\d+ cache_hits=\d+ duration=/, rec)
      end
    end

    # CLI-6, ER-1: a verbose run's log names what served it — the debug
    # service ready record from the preflight: address, version,
    # capabilities.
    def test_service_ready_record_in_a_verbose_run
      dir = File.join(FIXTURES, "asciidoc-messages")
      skip("the fixture asciidoc-messages is not there") unless Dir.exist?(dir)
      Dir.mktmpdir do |tmp|
        out = File.join(tmp, "site")
        code, log = cli_log(["-api", Servicetest.api, "-model", dir, "-out", out, "-v"])
        assert_equal CLI::ExitOK, code
        assert_match(/level=DEBUG msg="service ready" address=\S+ version=\S+ capabilities=/, log)
        rec = log.lines.grep(/service ready/).join
        assert_includes rec, "parse_sources"
        # the record is before the model is parsed: what serves precedes what is served
        assert log.index("service ready") < log.index("model parsed")
      end
    end

    # CLI-8: -dot names the program that lays a dot view out; a program
    # that cannot be run fails the macro, not the run (MC-21, MC-19), and
    # the site is still written.
    def test_dot_flag_wires_the_view_renderer
      dir = File.join(FIXTURES, "views")
      skip("the fixture views is not there") unless Dir.exist?(dir)
      Dir.mktmpdir do |tmp|
        out = File.join(tmp, "site")
        code, log = cli_log(["-api", Servicetest.api, "-model", dir, "-out", out, "-dot", "/nonexistent/dot"])
        assert_equal CLI::ExitOK, code
        assert_match(/cannot run dot/, log)
        assert File.file?(File.join(out, "index.html"))
      end
    end
  end
end
