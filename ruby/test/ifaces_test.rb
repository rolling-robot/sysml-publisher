# Copyright 2026 Petr Mukhachev
# SPDX-License-Identifier: MIT

# sysml-ifaces through the real stack, over the Go suite's ifaces fixture;
# the expectations are its // notes and tests.
require_relative "test_helper"

module SysmlPublisher
  module Macros
    class IfacesTest < Minitest::Test
      def setup
        @model = ModelFolder.new(dir: File.join(Minitest::Test::FIXTURES, "ifaces"),
                                 api: Servicetest.api).load
        # The pages the fixture's elements have: x (with its short-name
        # link ex), y, z, and the interfaces and connection, each with a
        # page; n, m and pkg have none. Tree layout under I.
        @pages = {}
        [["I", "I"], ["I::x", "I/x"], ["I::y", "I/y"], ["I::z", "I/z"],
         ["I::i1", "I/i1"], ["I::i2", "I/i2"], ["I::i3", "I/i3"],
         ["I::c1", "I/c1"], ["I::s1", "I/s1"], ["I::x4", "I/x4"]].each do |qn, dir|
          @pages[id(qn)] = dir
        end
      end

      def teardown
        @model.close rescue nil
      end

      def id(qualified_name)
        @model.props(qualified_name).element.id
      end

      # convert runs the macro on the page of the element the qualified
      # name names, and answers [html, warnings].
      def convert(macro, page)
        registry = Asciidoctor::Extensions.create
        warnings = []
        Macros.register(registry, model: @model, pages: Minitest::Test::MapPages.new(@pages),
                        warn: ->(w) { warnings << w })
        html = Asciidoctor.convert(macro, backend: "html5", header_footer: false,
                                   safe: :secure,
                                   attributes: { Macros::AttrElement => id(page) },
                                   extension_registry: registry)
        [html, warnings]
      end

      # items are the list's item texts as plain text, tags stripped.
      def items(html)
        html.scan(%r{<li>\s*<p>(.*?)</p>\s*</li>}m)
            .map { |(t)| t.gsub(/<[^>]*>/, "") }
      end

      def test_the_connections_the_ports_are_on
        cases = [
          ["no target: the page's part, x", "sysml-ifaces::[]", "I::x",
           ["i1 -> wy", "i3 -> wy, z", "c1 -> wy", "s1 -> ", "i2 -> z"]],
          ["explicit target x", "sysml-ifaces::x[]", "I::x",
           ["i1 -> wy", "i3 -> wy, z", "c1 -> wy", "s1 -> ", "i2 -> z"]],
          ["qualified target I::x", "sysml-ifaces::I::x[]", "I::x",
           ["i1 -> wy", "i3 -> wy, z", "c1 -> wy", "s1 -> ", "i2 -> z"]],
          ["from y's page: the parts on the other ends", "sysml-ifaces::[]", "I::y",
           ["i1 -> ex", "i3 -> ex, z", "c1 -> ex", "x4 -> z"]]
        ]
        cases.each do |(name, src, page, want)|
          html, warnings = convert(src, page)
          assert_empty warnings, name
          assert_equal want, items(html), name
        end
      end

      def test_the_name_attribute_says_how_they_are_named
        cases = [
          ["default: the short name when it has one", "sysml-ifaces::[]",
           ["i1 -> wy", "i3 -> wy, z", "c1 -> wy", "s1 -> ", "i2 -> z"]],
          ["short", "sysml-ifaces::[name=short]",
           ["i1 -> wy", "i3 -> wy, z", "c1 -> wy", "s1 -> ", "i2 -> z"]],
          ["long: the names", "sysml-ifaces::[name=long]",
           ["i1 -> y", "i3 -> y, z", "c1 -> y", "s1 -> ", "i2 -> z"]],
          ["LONG spelled in capitals", "sysml-ifaces::[name=LONG]",
           ["i1 -> y", "i3 -> y, z", "c1 -> y", "s1 -> ", "i2 -> z"]]
        ]
        cases.each do |(name, src, want)|
          html, _w = convert(src, "I::x")
          assert_equal want, items(html), name
        end
      end

      def test_the_connection_and_the_partners_link_to_their_pages
        html, _w = convert("sysml-ifaces::x[]", "I::x")
        # The short-named y shows its short name as the link text.
        assert_includes html, %q{<a href="../i1/index.html">i1</a> -> <a href="../y/index.html">wy</a>}
      end

      def test_a_part_with_no_ports_or_referenced_ports_drops_the_line
        %w[I::n I::m].each do |qn|
          html, warnings = convert("sysml-ifaces::[]", qn)
          assert_empty warnings, qn
          assert_equal "", html.strip, qn
        end
      end

      def test_the_errors
        cases = [
          ["not a part: a package", "sysml-ifaces::pkg[]",
           "I::x: sysml-ifaces::pkg[]: I::pkg is not a part (a Package); name a part"],
          ["not a part: an interface", "sysml-ifaces::i1[]",
           "I::x: sysml-ifaces::i1[]: I::i1 is not a part (an InterfaceUsage); name a part"],
          ["name not short or long", "sysml-ifaces::[name=tall]",
           %q{I::x: sysml-ifaces::[name=tall]: name "tall" is not short or long}],
          ["unknown target", "sysml-ifaces::nope[]",
           %q{I::x: sysml-ifaces::nope[]: the model has no element named "nope"}]
        ]
        cases.each do |(name, src, want)|
          html, warnings = convert(src, "I::x")
          assert_equal 1, warnings.length, name
          assert_equal want, warnings[0].to_s, name
          assert_includes html, "<div class=\"sysml-failed\">", name
        end
      end
    end
  end
end
