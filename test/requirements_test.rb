# Copyright 2026 Petr Mukhachev
# SPDX-License-Identifier: MIT

# The requirement relationship macros through the real stack, over the Go
# suite's requirements fixture; the expectations are its // notes.
require_relative "test_helper"

module SysmlPublisher
  module Macros
    class RequirementsTest < Minitest::Test
      def setup
        @model = ModelFolder.new(dir: File.join(Minitest::Test::FIXTURES, "requirements"),
                                 api: Servicetest.api).load
        # The tree's page folders, as the site lays them out: a, derived,
        # req, req2 have pages; probe and the unnamed requirements do not.
        @pages = {}
        [["Model::a", "Model/a"], %w{Model::'derived' Model/derived},
         ["Model::req", "Model/req"], ["Model::req2", "Model/req2"]].each do |qn, dir|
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
      def convert(macro, page, pages: @pages)
        registry = Asciidoctor::Extensions.create
        warnings = []
        Macros.register(registry, model: @model, pages: Minitest::Test::MapPages.new(pages),
                        warn: ->(w) { warnings << w })
        html = Asciidoctor.convert(macro, backend: "html5", header_footer: false,
                                   safe: :secure,
                                   attributes: { Macros::AttrElement => id(page) },
                                   extension_registry: registry)
        [html, warnings]
      end

      def items(html, role)
        list = html[/class="ulist #{role}".*?<\/ul>/m]
        return [] if list.nil?

        list.scan(%r{<li>\s*<p>(.*?)</p>}).flatten
      end

      def test_derived_from
        # req2 derives from 'derived' and from 'x<y', whose name has
        # markup characters; the list escapes it.
        html, = convert("sysml-derived-from::Model::req2[]", "Model::req")
        assert_equal ["<a href=\"../derived/index.html\">derived</a>", "x&lt;y"],
                     items(html, "sysml-derived-from")
        # The requirement derived from another, on its page.
        html, = convert("sysml-derived-from::[]", "Model::'derived'")
        assert_equal [%q{<a href="../req/index.html">req</a>}], items(html, "sysml-derived-from")
        # Nothing to derive from drops the line.
        html, = convert("sysml-derived-from::[]", "Model::req")
        assert_empty items(html, "sysml-derived-from")
      end

      def test_derives
        # The requirements derived from it, by quoted name from another
        # page; the page's own element is not linked (MC-18).
        html, = convert(%q{sysml-derives::'derived'[]}, "Model::req2")
        assert_equal ["req2"], items(html, "sysml-derives")
        refute_includes html, %q{<a href="../req2/index.html">}
        # Nothing derives from req2; the line is dropped.
        html, = convert("sysml-derives::[]", "Model::req2")
        assert_empty items(html, "sysml-derives")
      end

      def test_satisfied_by
        # Explicit and implicit subject: a names its satisfier, probe
        # asserts its owner — a satisfy with no by answers the Base
        # library's `that` feature as its satisfying feature (§13, 22),
        # no element of the model, so the owner stands in. The
        # satisfying parts link to their pages (MC-18); probe has no
        # page, so it shows as text.
        html, = convert("sysml-satisfied-by::[]", "Model::req")
        assert_equal [%q{<a href="../a/index.html">a</a>}, "probe"],
                     items(html, "sysml-satisfied-by")
        # A requirement with no relationships drops the line.
        html, = convert("sysml-satisfied-by::[]", "Model::req2")
        assert_empty items(html, "sysml-satisfied-by")
      end

      def test_satisfies
        # The satisfier named in the by, on its page, with the doc after
        # the name as plain text.
        html, = convert("sysml-satisfies::[]", "Model::a")
        assert_equal [%q{<a href="../req/index.html">req</a>: The system shall do X.}],
                     items(html, "sysml-satisfies")
        # doc=false leaves the name alone.
        html, = convert("sysml-satisfies::[doc=false]", "Model::a")
        assert_equal [%q{<a href="../req/index.html">req</a>}], items(html, "sysml-satisfies")
        # The owner of a satisfy without a by, by target; req is the
        # page's own element: shown as text, not linked (MC-18).
        html, = convert("sysml-satisfies::probe[]", "Model::req")
        assert_equal ["req: The system shall do X."], items(html, "sysml-satisfies")
        refute_includes html, %q{<a href="../req/index.html">}
        # An element satisfying nothing drops the line.
        html, = convert("sysml-satisfies::req2[]", "Model::a")
        assert_empty items(html, "sysml-satisfies")
      end

      def test_satisfies_the_positional_false_is_a_rep_language
        # rep is the first positional attribute: [false] names the
        # language "false", which no requirement has, so every item falls
        # back to its default text, documentation shown (MC-33).
        registry = Asciidoctor::Extensions.create
        warnings = []
        Macros.register(registry, model: @model, pages: Minitest::Test::MapPages.new(@pages),
                        warn: ->(w) { warnings << w })
        html = Asciidoctor.convert("sysml-satisfies::[false]", backend: "html5", header_footer: false,
                                   safe: :secure,
                                   attributes: { Macros::AttrElement => id("Model::a") },
                                   extension_registry: registry)
        assert_equal [%q{<a href="../req/index.html">req</a>: The system shall do X.}],
                     items(html, "sysml-satisfies")
        assert_equal 1, warnings.length
        assert_equal %q{Model::a: sysml-satisfies::[rep=false]: no list item has a representation in language "false"},
                     warnings[0].to_s
      end

      def test_satisfies_a_doc_value_that_is_neither_true_nor_false_fails
        html, warnings = convert("sysml-satisfies::a[doc=maybe]", "Model::req")
        assert_equal 1, warnings.length
        assert_equal %q{Model::req: sysml-satisfies::a[doc=maybe]: doc "maybe" is not true or false},
                     warnings[0].to_s
        assert_includes html, "<div class=\"sysml-failed\">"
      end

      def test_assumptions
        # The assumptions are named as their docs read: the unnamed one's
        # docs alone (its name is empty), c2 as `name: doc` — the export
        # carries assume-constraint docs now (§13, 17 fixed in the
        # 2026-12-15 nightly). The required constraint is no assumption.
        html, = convert("sysml-assumptions::[]", "Model::req")
        assert_equal ["constraint text", "c2: other constraint text"],
                     items(html, "sysml-assumptions")
        # No assumptions drops the line.
        html, = convert("sysml-assumptions::[]", "Model::req2")
        assert_empty items(html, "sysml-assumptions")
      end

      def test_a_target_that_is_not_a_requirement_fails
        %w[sysml-derived-from sysml-derives sysml-satisfied-by sysml-assumptions].each do |macro|
          html, warnings = convert("#{macro}::a[]", "Model::req")
          assert_equal 1, warnings.length, macro
          assert_equal "Model::req: #{macro}::a[]: Model::a is a PartUsage, not a requirement; name a requirement",
                       warnings[0].to_s, macro
          assert_includes html, "<div class=\"sysml-failed\">", macro
        end
      end
    end
  end
end
