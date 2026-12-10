# Copyright 2026 Petr Mukhachev
# SPDX-License-Identifier: MIT

# sysml-iface-ends through the real stack, over the Go suite's iface-ends
# fixture; the expectations are its // notes.
require_relative "test_helper"

module SysmlPublisher
  module Macros
    class IfaceEndsTest < Minitest::Test
      def setup
        @model = ModelFolder.new(dir: File.join(Minitest::Test::FIXTURES, "iface-ends"),
                                 api: Servicetest.api).load
        # The pages the fixture's elements have: I, sys and x (the parts
        # with representations), with the tree's folder layout.
        @pages = {}
        [["I", "I"], ["I::sys", "I/sys"], ["I::sys::x", "I/sys/x"]].each do |qn, dir|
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

      # items are the list's item texts, links stripped, each unescaped.
      def items(html)
        html.scan(%r{<li>\s*<p>(.*?)</p>\s*</li>}m)
            .map { |(t)| CGI.unescapeHTML(t.gsub(/<[^>]*>/, "")) }
      end

      def test_the_ends_of_the_fixtures_interfaces
        cases = [
          ["connect (a, b): source and target", "sysml-iface-ends::i1[]", %w[ex.p y.p]],
          ["connect a to b", "sysml-iface-ends::i2[]", %w[ex.q y.q]],
          ["ends named by an interface def", "sysml-iface-ends::i4[]", %w[ex.p y.p z.p]],
          ["n-ary, unnamed ends", "sysml-iface-ends::i5[]", %w[ex.p y.p z.p]],
          ["source declared second, listed first", "sysml-iface-ends::i8[]", %w[ex.r z.r]],
          ["a connection", "sysml-iface-ends::c1[]", %w[ex.p z.p]],
          ["qualified target", "sysml-iface-ends::I::sys::i2[]", %w[ex.q y.q]],
          ["no target: the page's interface", "sysml-iface-ends::[]", %w[ex.p y.p]]
        ]
      end

      def test_no_target_an_interface_def_its_ends_names
        html, warnings = convert("sysml-iface-ends::[]", "I::D")
        assert_empty warnings
        assert_equal %w[supplier consumer], items(html)
      end

      def test_the_name_attribute_says_how_segments_are_named
        cases = [
          ["default: the short name when it has one", "sysml-iface-ends::i1[]", %w[ex.p y.p]],
          ["short: the short name when it has one", "sysml-iface-ends::i1[name=short]", %w[ex.p y.p]],
          ["long: the names", "sysml-iface-ends::i1[name=long]", %w[x.p y.p]],
          ["LONG spelled in capitals", "sysml-iface-ends::i1[name=LONG]", %w[x.p y.p]],
          ["default with depth", "sysml-iface-ends::i1[depth=2]", ["ex :: p", "y :: p"]],
          ["short with depth", "sysml-iface-ends::i1[name=short,depth=2]", ["ex :: p", "y :: p"]]
        ]
        cases.each do |(name, src, want)|
          html, _w = convert(src, "I::sys")
          assert_equal want, items(html), name
        end
      end

      def test_a_short_named_segment_with_a_page_is_linked_its_text_the_short_name
        html, _w = convert("sysml-iface-ends::i1[]", "I::sys")
        assert_includes html, %q{<a href="x/index.html">ex</a>.p}
      end

      def test_depth
        cases = [
          ["no depth: as written", "sysml-iface-ends::i1[]", %w[ex.p y.p]],
          ["depth 1: the port", "sysml-iface-ends::i1[depth=1]", %w[p p]],
          ["depth as the second positional attribute", "sysml-iface-ends::i1[rep=x, 1]", %w[p p]],
          ["depth 2: part and port", "sysml-iface-ends::i1[depth=2]", ["ex :: p", "y :: p"]],
          ["depth 3: the owner of the part too", "sysml-iface-ends::i1[depth=3]", ["sys :: ex :: p", "sys :: y :: p"]],
          ["all: the qualified path", "sysml-iface-ends::i1[depth=all]", ["I :: sys :: ex :: p", "I :: sys :: y :: p"]],
          ["all in capitals", "sysml-iface-ends::i1[depth=ALL]", ["I :: sys :: ex :: p", "I :: sys :: y :: p"]],
          ["deeper than the path: the whole path", "sysml-iface-ends::i1[depth=9]", ["I :: sys :: ex :: p", "I :: sys :: y :: p"]],
          ["quoted name with depth", "sysml-iface-ends::i9[depth=2]", ["ex :: de-icing fluid", "y :: de-icing fluid"]],
          ["quoted name as written", "sysml-iface-ends::i9[]", ["ex.de-icing fluid", "y.de-icing fluid"]],
          ["interface def ends: names only", "sysml-iface-ends::D[depth=all]", %w[supplier consumer]]
        ]
        cases.each do |(name, src, want)|
          html, _w = convert(src, "I::sys")
          assert_equal want, items(html), name
        end
      end

      def test_with_depth_every_segment_with_a_page_is_a_link_owners_included
        html, _w = convert("sysml-iface-ends::i1[depth=all]", "I::sys")
        # The segments link even when the segment is the page's own
        # element: sys links to its own page (MC-18's iface-ends rule).
        assert_includes html,
                        %(<a href="../index.html">I</a> :: <a href="index.html">sys</a> :: <a href="x/index.html">ex</a> :: p)
      end

      def test_the_errors
        cases = [
          ["no ends: the page's part", "sysml-iface-ends::[]",
           "I::sys: sysml-iface-ends::[]: I::sys has no ends; name an interface or connection"],
          ["no ends: a target", "sysml-iface-ends::x[]",
           "I::sys: sysml-iface-ends::x[]: I::sys::x has no ends; name an interface or connection"],
          ["depth zero", "sysml-iface-ends::i1[depth=0]",
           %q{I::sys: sysml-iface-ends::i1[depth=0]: depth "0" is not a positive number or all}],
          ["depth not a number", "sysml-iface-ends::i1[depth=two]",
           %q{I::sys: sysml-iface-ends::i1[depth=two]: depth "two" is not a positive number or all}],
          ["name not short or long", "sysml-iface-ends::i1[name=tall]",
           %q{I::sys: sysml-iface-ends::i1[name=tall]: name "tall" is not short or long}],
          ["unknown target", "sysml-iface-ends::nope[]",
           %q{I::sys: sysml-iface-ends::nope[]: the model has no element named "nope"}]
        ]
        cases.each do |(name, src, want)|
          html, warnings = convert(src, "I::sys")
          assert_equal 1, warnings.length, name
          assert_equal want, warnings[0].to_s, name
          assert_includes html, "<div class=\"sysml-failed\">", name
        end
      end
    end
  end
end
