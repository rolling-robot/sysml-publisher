# Copyright 2026 Petr Mukhachev
# SPDX-License-Identifier: MIT

# test_helper is every test's setup: the library, the service helper, and
# the fixtures' folder.
$LOAD_PATH.unshift(File.expand_path("../lib", __dir__))
$LOAD_PATH.unshift(__dir__)

require "sysml_publisher"
require "servicetest"

require "json"
require "minitest/autorun"
require "stringio"

module Minitest
  class Test
    # fixtures is the models' folder, shared with the Go suite (§8).
    FIXTURES = File.expand_path("../testdata", __dir__)

    # MapPages is a Pages over a Hash of id to site path: the tests' map,
    # the Go tests' map-as-Pages. A path is the page's folder, "" for the
    # root; links between them are the tree's relative ones.
    class MapPages
      def initialize(map)
        @map = map
      end

      def href(from, to)
        f, d = @map[from], @map[to]
        return nil unless f && d

        [SysmlPublisher::Tree::Tree.href(SysmlPublisher::Tree::Node.new(dir: f), SysmlPublisher::Tree::Node.new(dir: d)), true]
      end
    end

    # quiet_cli runs the CLI with its log swallowed, for exit-code and
    # file assertions.
    def quiet_cli(argv)
      SysmlPublisher::CLI.run(argv:, stderr: StringIO.new, stdout: StringIO.new)
    end

    # cli_log runs the CLI and answers the log records it wrote.
    def cli_log(argv)
      stderr = StringIO.new
      code = SysmlPublisher::CLI.run(argv:, stderr:, stdout: StringIO.new)
      [code, stderr.string]
    end
  end
end
