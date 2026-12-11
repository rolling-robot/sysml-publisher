# Copyright 2026 Petr Mukhachev
# SPDX-License-Identifier: MIT

# The rep attribute of the list macros (MC-33) through the real stack,
# over the Go suite's replists fixture; the // notes state the expected
# items.
require_relative "test_helper"

module SysmlPublisher
  module Macros
    class RepListsTest < Minitest::Test
      def setup
        @model = ModelFolder.new(dir: File.join(FIXTURES, "replists"),
                                 api: Servicetest.api).load
        @tree = Tree.build(model: @model)
      end

      def teardown
        @model.close rescue nil
      end

      def page_id(dir)
        n = @tree.pages.find { |n| n.dir == dir }
        flunk("no page at #{dir}; have #{@tree.pages.map(&:dir).inspect}") unless n
        n.id
      end

      # render converts src on the page at dir, with the tree as Pages;
      # answers [html, warnings].
      def render(src, dir)
        registry = Asciidoctor::Extensions.create
        warnings = []
        Macros.register(registry, model: @model, pages: @tree, warn: ->(w) { warnings << w })
        html = Asciidoctor.convert(src, backend: "html5", header_footer: false,
                                   safe: :secure,
                                   attributes: { Macros::AttrElement => page_id(dir) },
                                   extension_registry: registry)
        [html, warnings]
      end

      # paragraphs is a conversion's paragraphs and list items as plain
      # text, the Go tests' extraction.
      def paragraphs(html)
        html.scan(/<p>(.*?)<\/p>/).map(&:first).map do |t|
          text = CGI.unescapeHTML(t.gsub(/<[^>]*>/, "")).strip
          text.empty? ? nil : text
        end.compact
      end

      def href(from_dir, to_dir)
        f = @tree.pages.find { |n| n.dir == from_dir }
        t = @tree.pages.find { |n| n.dir == to_dir }
        flunk("no page at #{to_dir}") unless f && t
        href, ok = @tree.href(f.id, t.id)
        flunk("no page at #{to_dir}") unless ok
        href
      end

      # MC-33: each item's text is its representation in the language —
      # own first, else the nearest inherited over its specializations —
      # parsed as AsciiDoc: markup processed, literal text escaped, and
      # the sysml-* macros in it describing the item's element, linking
      # their pages from the page the list is on. An element with none in
      # the language falls back to the default text, and the macro warns
      # once, saying how many items fell back.
      def test_member_list_rep_items
        html, warnings = render("sysml-member-list::[adoc]", "R/Parts")
        want = [
          "round and a < b",              # Wheel, its own representation
          "Frame",                        # no representation: the default text
          "named R::Parts::Skid; see i1", # Skid; the macros name the item's element
          "w = 2 * pi r",                 # Mount, monospace
          "round and a < b",              # w, inheriting Wheel's
          "f (Frame)",                    # Frame's usage: nothing to inherit
          "named R::Parts::s; see i1",    # s, inheriting Skid's
          "w = 2 * pi r"                  # m, inheriting Mount's
        ]
        assert_equal want, paragraphs(html)
        # the markup is processed, the literal text escaped
        assert_includes html, "<strong>round</strong> and a &lt; b"
        assert_includes html, "<code>w = 2 * pi r</code>"
        # an item's representation is not linked; the fallback name is,
        # when the element has a page
        refute_includes html, ">Wheel</a>"
        refute_includes html, ">f</a>"
        # the macros in a rep body link their pages from the page being
        # converted (MC-18), not from the item's element's page
        page = href("R/Parts", "R/Iface/i1")
        assert_includes html, %(<a href="#{page}">i1</a>)
        # a link read from the item's element would lead from Skid's
        # page, one folder deeper
        refute_includes html, %(href="#{href('R/Parts/Skid', 'R/Iface/i1')}")
        assert_equal 1, warnings.length
        assert_equal 'R::Parts: sysml-member-list::[rep=adoc]: 2 of 8 list items have no representation in language "adoc"',
                     warnings[0].to_s
      end

      # MC-33: a language no item has a representation in falls back for
      # every item, and the macro says so.
      def test_member_list_rep_no_item_has_the_language
        html, warnings = render("sysml-member-list::[java]", "R/Parts")
        want = ["Wheel", "Frame", "Skid", "Mount", "w (Wheel)", "f (Frame)", "s (Skid)", "m (Mount)"]
        assert_equal want, paragraphs(html)
        assert_equal 1, warnings.length
        assert_equal 'R::Parts: sysml-member-list::[rep=java]: no list item has a representation in language "java"',
                     warnings[0].to_s
      end

      # MC-33: without rep the lists are the default ones, the pageable
      # members linked, and no warning.
      def test_member_list_without_rep
        html, warnings = render("sysml-member-list::[]", "R/Parts")
        want = ["Wheel", "Frame", "Skid", "Mount", "w (Wheel)", "f (Frame)", "s (Skid)", "m (Mount)"]
        assert_equal want, paragraphs(html)
        assert_equal 6, html.scan("<a href=").length
        assert_empty warnings
      end

      # MC-33: each item of sysml-iface-ends is the connected feature's
      # representation; the other end falls back, and the depth
      # attribute still shapes the fallback text.
      def test_iface_ends_rep_items
        html, warnings = render("sysml-iface-ends::i1[adoc]", "R/Iface/y")
        # both ends chain to Box's p, so both show its representation
        want = ["the p port, R::Iface::Box::p", "the p port, R::Iface::Box::p"]
        assert_equal want, paragraphs(html)
        assert_includes html, %(<a href="#{href('R/Iface/y', 'R/Iface/Box/p')}">R::Iface::Box::p</a>)
        assert_empty warnings

        html, warnings = render("sysml-iface-ends::c2[adoc, 1]", "R/Iface/y")
        # one end shows the p port's representation; the other, y.s, has
        # none and falls back to its depth-1 name
        assert_equal ["the p port, R::Iface::Box::p", "s"], paragraphs(html)
        assert_equal 1, warnings.length
        assert_equal 'R::Iface::y: sysml-iface-ends::c2[rep=adoc, depth=1]: 1 of 2 list items have no representation in language "adoc"',
                     warnings[0].to_s

        # without rep the ends are the chain as written
        html, warnings = render("sysml-iface-ends::c2[]", "R/Iface/y")
        assert_equal ["x.p", "y.s"], paragraphs(html)
        assert_empty warnings
      end

      # MC-33: each item of sysml-ifaces is the connection's
      # representation; one connection falls back to its default text.
      def test_ifaces_rep_items
        html, warnings = render("sysml-ifaces::[adoc]", "R/Iface/Box")
        want = ["the i1 connection, R::Iface::i1", "c2 -> y"]
        assert_equal want, paragraphs(html)
        assert_includes html, %(<a href="#{href('R/Iface/Box', 'R/Iface/i1')}">R::Iface::i1</a>)
        assert_equal 1, warnings.length
        assert_equal 'R::Iface::Box: sysml-ifaces::[rep=adoc]: 1 of 2 list items have no representation in language "adoc"',
                     warnings[0].to_s

        html, warnings = render("sysml-ifaces::[]", "R/Iface/y")
        assert_equal ["c1 -> z", "c2 -> Box"], paragraphs(html)
        assert_empty warnings
      end

      # MC-33: each item of sysml-derived-from is the listed
      # requirement's representation; a requirement with none falls
      # back, and the macro warns.
      def test_derived_from_rep_items
        html, warnings = render("sysml-derived-from::[adoc]", "R/Reqs/req3")
        assert_equal ["the requirement, R::Reqs::req"], paragraphs(html)
        # the qualified name in the body names the item's element — req
        # — and links req's page from req3's page (MC-18); from req
        # itself the name would stay unlinked
        assert_includes html, %(<a href="#{href('R/Reqs/req3', 'R/Reqs/req')}">R::Reqs::req</a>)
        assert_empty warnings

        html, warnings = render("sysml-derived-from::[adoc]", "R/Reqs/req4")
        assert_equal ["req2"], paragraphs(html)
        assert_equal 1, warnings.length
        assert_equal 'R::Reqs::req4: sysml-derived-from::[adoc]: no list item has a representation in language "adoc"',
                     warnings[0].to_s
      end

    end
  end
end
