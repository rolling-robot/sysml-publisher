# Copyright 2026 Petr Mukhachev
# SPDX-License-Identifier: MIT

# The user's macros file (CLI-10, CFG-7, MC-35): -macros loads a Ruby file
# whose macros render on the pages like the sysml-* ones, and whose
# problems are reported, not hidden.
require_relative "test_helper"

module SysmlPublisher
  class MacrosFileTest < Minitest::Test
    MODEL = <<~'SYSML'
      package M {
        part def pd {
          attribute mass = 5;
          rep language "adoc" /* mass: my-mass:[] */
        }
      }
    SYSML

    def setup
      @dir = Dir.mktmpdir("macros-file-test")
      File.write(File.join(@dir, "m.sysml"), MODEL)
      @out = File.join(@dir, "site")
    end

    def teardown
      FileUtils.remove_entry(@dir)
    end

    def run_with_macros(content)
      file = File.join(@dir, "macros.rb")
      File.write(file, content) unless content.nil?
      cli_log(["-api", Servicetest.api, "-model", @dir, "-out", @out, "-macros", file])
    end

    # CLI-10, MC-35: a macro of the user's own renders on the page, with
    # the same Call as the built-ins — the context element, evaluation,
    # the model — and the run succeeds.
    def test_the_user_macro_renders
      code, log = run_with_macros(<<~'RUBY')
        inline("my-mass") { |c|
          id = c.target.empty? ? c.element.id : c.name_target
          v = c.evaluate("mass")
          Macros.escape(v.to_s)
        }
      RUBY
      assert_equal CLI::ExitOK, code, log
      page = File.read(File.join(@out, "M", "pd", "index.html"))
      assert_includes page, "mass: 5"
    end

    # MC-1, MC-35: the sysml- prefix is not reserved against the user; a
    # macro named sysml-my renders like any other.
    def test_a_user_macro_may_be_named_sysml_something
      File.write(File.join(@dir, "m.sysml"),
                 MODEL.sub("my-mass:[]", "sysml-my:[]"))
      code, log = run_with_macros(<<~'RUBY')
        inline("sysml-my") { |c| Macros.escape("mine") }
      RUBY
      assert_equal CLI::ExitOK, code, log
      page = File.read(File.join(@out, "M", "pd", "index.html"))
      assert_includes page, "mass: mine"
    end

    # MC-35: a macro that fails in use leaves the placeholder and a
    # warning, as a built-in's does, and the run goes on.
    def test_a_failing_user_macro_leaves_a_placeholder_and_a_warning
      code, log = run_with_macros(<<~'RUBY')
        inline("my-mass") { |_c| raise "no mass here" }
      RUBY
      assert_equal CLI::ExitOK, code, log
      page = File.read(File.join(@out, "M", "pd", "index.html"))
      assert_includes page, 'class="sysml-failed"'
      assert_includes page, Macros.escape("my-mass:[]: no mass here")
      # one warning, its fields kept apart: msg the message, page and
      # macro and location (MC-19)
      lines = log.lines.grep(/my-mass/).map(&:strip)
      assert_equal 1, lines.length
      assert_match(/msg="no mass here" page="M::pd" macro="my-mass:\[\]" location=/, log)
    end

    # MC-35, CLI-10: a name the tool's macros already use is refused when
    # the file registers it, naming the name; the run fails, nothing is
    # written.
    def test_a_builtin_macro_name_is_refused
      code, log = run_with_macros(<<~'RUBY')
        inline("sysml-name") { |_c| "shadowed" }
      RUBY
      assert_equal CLI::ExitFailure, code
      assert_match(/loading the macros file .*macros\.rb: the macro name sysml-name is this tool's/, log)
      refute File.exist?(File.join(@out, "index.html"))
    end

    # CLI-10: an error the file raises while it is evaluated fails the
    # run, naming the file and the error; nothing is written.
    def test_a_macros_file_that_raises_fails_the_run
      code, log = run_with_macros("raise 'boom'")
      assert_equal CLI::ExitFailure, code
      assert_match(/loading the macros file .*macros\.rb: boom/, log)
      refute File.exist?(File.join(@out, "index.html"))
    end

    # CLI-10: a syntax error in the file is the file's error too (a
    # ScriptError, not a StandardError).
    def test_a_macros_file_with_a_syntax_error_fails_the_run
      code, log = run_with_macros("inline(")
      assert_equal CLI::ExitFailure, code
      assert_match(/loading the macros file .*macros\.rb: .*syntax error/, log)
      refute File.exist?(File.join(@out, "index.html"))
    end

    # CLI-10: the file must exist; a missing one is a usage error (exit
    # 2), like -config's file.
    def test_a_missing_macros_file_is_a_usage_error
      code, log = cli_log(["-api", Servicetest.api, "-model", @dir, "-out", @out,
                           "-macros", File.join(@dir, "noSuch.rb")])
      assert_equal CLI::ExitUsage, code
      assert_match(/the macros file .*noSuch\.rb does not exist \(CLI-10\)/, log)
    end

    # CLI-10: several -macros files load in the order given, each with
    # the same registry, so the second sees the first's macros too.
    def test_several_macros_files_load_in_order
      File.write(File.join(@dir, "m.sysml"),
                 MODEL.sub("mass: my-mass:[]", "mass: my-mass:[] other: my-other:[]"))
      first = File.join(@dir, "one.rb")
      second = File.join(@dir, "two.rb")
      File.write(first, 'inline("my-mass") { |_c| Macros.escape("one") }')
      File.write(second, 'inline("my-other") { |c| Macros.escape("two: #{c.evaluate("mass")}") }')
      code, log = cli_log(["-api", Servicetest.api, "-model", @dir, "-out", @out,
                           "-macros", first, "-macros", second])
      assert_equal CLI::ExitOK, code, log
      page = File.read(File.join(@out, "M", "pd", "index.html"))
      assert_includes page, "mass: one"
      # the second file's macro ran as well
      assert_includes page, "other: two: 5"
    end

    # CLI-10: a missing file among several is a usage error naming it.
    def test_a_missing_macros_file_among_several_is_a_usage_error
      first = File.join(@dir, "one.rb")
      File.write(first, 'inline("my-mass") { |_c| Macros.escape("one") }')
      code, log = cli_log(["-api", Servicetest.api, "-model", @dir, "-out", @out,
                           "-macros", first, "-macros", File.join(@dir, "noSuch.rb")])
      assert_equal CLI::ExitUsage, code
      assert_match(/the macros file .*noSuch\.rb does not exist \(CLI-10\)/, log)
    end

    # CFG-7: the config file may name the macros files — a string or an
    # array of them — loaded in the order written, read as -macros names
    # theirs (CFG-3: the flags win, cli_test pins that). The config file
    # this run reads is the one -config names.
    def test_the_config_file_may_name_the_macros_files
      File.write(File.join(@dir, "m.sysml"),
                 MODEL.sub("mass: my-mass:[]", "mass: my-mass:[] other: my-other:[]"))
      one = File.join(@dir, "one.rb")
      two = File.join(@dir, "two.rb")
      File.write(one, 'inline("my-mass") { |_c| Macros.escape("one") }')
      File.write(two, 'inline("my-other") { |_c| Macros.escape("two") }')
      config = File.join(@dir, "cfg.toml")
      File.write(config, "[macros]\nfile = [\"#{one}\", \"#{two}\"]\n")
      code, log = cli_log(["-api", Servicetest.api, "-model", @dir, "-out", @out, "-config", config])
      assert_equal CLI::ExitOK, code, log
      page = File.read(File.join(@out, "M", "pd", "index.html"))
      assert_includes page, "mass: one"
      assert_includes page, "other: two"
    end
  end
end
