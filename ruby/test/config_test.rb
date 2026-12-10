# Copyright 2026 Petr Mukhachev
# SPDX-License-Identifier: MIT

# The config file (CFG-1..CFG-6) and its TOML subset reader.
require_relative "test_helper"

module SysmlPublisher
  class TomlTest < Minitest::Test
    def read(s)
      Toml.read(s)
    end

    def test_tables_and_quoted_strings
      assert_equal({ "source" => { "dir" => "./model" },
                     "site" => { "title" => "The Plant" } },
                   read("[source]\ndir = \"./model\"\n[site]\ntitle = \"The Plant\"\n"))
    end

    def test_comments_and_blank_lines
      assert_equal({ "site" => { "dir" => "./site" } },
                   read("# a comment\n[site] # inline\n\ndir = \"./site\" # trailing\n"))
    end

    def test_escapes
      assert_equal({ "site" => { "title" => "a\"b\\c" } },
                   read("[site]\ntitle = \"a\\\"b\\\\c\"\n"))
    end

    def test_refuses_a_value_outside_a_table
      e = assert_raises(Toml::Error) { read("answer = 42\n") }
      assert_match(/outside a table/, e.message)
    end

    def test_refuses_numbers_and_bare_words
      e = assert_raises(Toml::Error) { read("[site]\ntitle = 42\n") }
      assert_match(/only a quoted string/, e.message)
      e = assert_raises(Toml::Error) { read("[site]\ntitle = Plant\n") }
      assert_match(/only a quoted string/, e.message)
    end

    def test_refuses_inline_tables_and_arrays
      e = assert_raises(Toml::Error) { read("[site]\nbaseURL = {x = 1}\n") }
      assert_match(/only a quoted string/, e.message)
    end
  end

  class ConfigTest < Minitest::Test
    def config(content)
      f = Tempfile.new(["sysml-publish-test", ".toml"])
      f.write(content)
      f.close
      Config.load(f.path, must_exist: true)
    ensure
      f&.unlink
    end

    def test_all_keys
      c = config(<<~TOML)
        [source]
        dir = "./model"
        api = "localhost:50051"
        [site]
        dir = "./site"
        title = "T"
        baseURL = "https://plant.example/"
      TOML
      assert_equal "./model", c.source_dir
      assert_equal "localhost:50051", c.source_api
      assert_equal "./site", c.site_dir
      assert_equal "T", c.site_title
      assert_equal "https://plant.example/", c.site_base_url
    end

    def test_absent_file_is_no_config_when_not_must_exist
      assert_equal "", Config.load("/nonexistent/sysml-publish.toml", must_exist: false).source_api
    end

    def test_missing_explicit_file_is_an_error
      e = assert_raises(Error) { Config.load("/nonexistent/config.toml", must_exist: true) }
      assert_match(/no such file/, e.message)
    end

    def test_unknown_top_key_names_the_key
      e = assert_raises(Error) { config("[other]\ndir = \"x\"\n") }
      assert_match(/unknown key "other": want a \[source\] or \[site\] section/, e.message)
    end

    def test_unknown_inner_key_names_the_key
      e = assert_raises(Error) { config("[source]\nnope = \"x\"\n") }
      assert_match(/unknown key "source.nope": want one of dir, api/, e.message)
    end

    def test_base_url_must_be_absolute
      e = assert_raises(Error) { config("[site]\nbaseURL = \"plant.example\"\n") }
      assert_match(/not an absolute URL/, e.message)
      e = assert_raises(Error) { config("[site]\nbaseURL = \"\"\n") }
      assert_match(/not an absolute URL/, e.message)
    end
  end
end
