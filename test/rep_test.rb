# Copyright 2026 Petr Mukhachev
# SPDX-License-Identifier: MIT

# sysml-rep and sysml-rep:: through the real stack, over the Go suite's
# rep fixture; the expectations are its // notes.
require_relative "test_helper"

module SysmlPublisher
  module Macros
    class RepTest < Minitest::Test
      def setup
        @model = ModelFolder.new(dir: File.join(Minitest::Test::FIXTURES, "rep"),
                                 api: Servicetest.api).load
      end

      def teardown
        @model.close rescue nil
      end

      def id(qualified_name)
        @model.props(qualified_name).element.id
      end

      # render converts the source for the page of the element the
      # qualified name names, and answers [html, warnings].
      def render(src, page, pages: nil)
        registry = Asciidoctor::Extensions.create
        warnings = []
        Macros.register(registry, model: @model, pages: pages && Minitest::Test::MapPages.new(pages),
                        warn: ->(w) { warnings << w })
        html = Asciidoctor.convert(src, backend: "html5", header_footer: false,
                                   safe: :secure,
                                   attributes: { Macros::AttrElement => id(page) },
                                   extension_registry: registry)
        [html, warnings]
      end

      def test_the_inline_macro_shows_the_representation
        cases = [
          { name: "own element", page: "R::Engine", src: "sysml-rep:[python]",
            want: "power = torque * speed" },
          { name: "quoted language", page: "R::Engine", src: %(sysml-rep:["python"]),
            want: "power = torque * speed" },
          { name: "any letter case, several joined in order", page: "R::Engine", src: "sysml-rep:[LATEX]",
            want: "P = \\tau \\omega\n\\omega = 2 \\pi n" },
          { name: "inline AsciiDoc processed", page: "R::Engine", src: "sysml-rep:[md]",
            want: "<strong>bold</strong> and <em>em</em> and a &lt; b" },
          # On Engine's own page the name stays unlinked (MC-18).
          { name: "a sysml-name inside runs and names the body's element", page: "R::Engine",
            src: "sysml-rep:[sayname]", want: "Named: Engine" },
          { name: "another element, the < and > escaped as source", page: "R::Engine",
            src: "sysml-rep:Other[ocl]", want: "self.mass &gt; 0 and a &lt; b" },
          { name: "qualified name", page: "R::Engine", src: "sysml-rep:R::Other[OCL]",
            want: "self.mass &gt; 0 and a &lt; b" },
          # e : Engine owns no representation: the nearest inherited one.
          { name: "short name, from a usage's page", page: "R::e", src: "sysml-rep:E[python]",
            want: "power = torque * speed" },
          { name: "inherited representation when the element owns none", page: "R::e",
            src: "sysml-rep:[python]", want: "power = torque * speed" },
          { name: "inherited representations joined in order", page: "R::e",
            src: "sysml-rep:[LATEX]", want: "P = \\tau \\omega\n\\omega = 2 \\pi n" },
          { name: "an inherited body names the element it is shown for", page: "R::e",
            src: "sysml-rep:[sayname]", want: "Named: e" },
          { name: "the nearest inherited representation, not a farther one", page: "R::Engine",
            src: "sysml-rep:m[chain]", want: "mid" },
          { name: "the walk past an owner without the language", page: "R::Engine",
            src: "sysml-rep:n[chain]", want: "base" }
        ]
        cases.each do |c|
          html, warnings = render("Rep: #{c[:src]}.", c[:page])
          assert_includes html, "Rep: #{c[:want]}.", c[:name]
          assert_empty warnings, c[:name]
        end
      end

      def test_a_body_s_names_the_target_not_the_page
        # The name inside links to the target's page from the page the rep
        # is shown on (MC-18), not from the target's (MC-2).
        engine, e = id("R::Engine"), id("R::e")
        html, _w = render("Rep: sysml-rep:E[sayname].", "R::e",
                          pages: { engine => "R/Engine", e => "R/e" })
        href = Tree::Tree.href(Tree::Node.new(dir: "R/e"), Tree::Node.new(dir: "R/Engine"))
        assert_includes html, %(Rep: Named: <a href="#{href}">Engine</a>.)
      end

      def test_the_errors
        cases = [
          { name: "no representation own or inherited", page: "R::e", src: "sysml-rep:[ocl]",
            want: 'R::e: sysml-rep:[ocl]: R::e has no representation in language "ocl", own or inherited' },
          { name: "no language", page: "R::Engine", src: "sysml-rep:Other[]",
            want: "R::Engine: sysml-rep:Other[]: no language named; write sysml-rep:[<element>][<language>] (block: sysml-rep::[<element>][<language>])" },
          { name: "unknown element", page: "R::Engine", src: "sysml-rep:Nothing[ocl]",
            want: %q{R::Engine: sysml-rep:Nothing[ocl]: the model has no element named "Nothing"} }
        ]
        cases.each do |c|
          html, warnings = render(c[:src], c[:page])
          assert_equal 1, warnings.length, c[:name]
          assert_equal c[:want], warnings[0].to_s, c[:name]
          assert_includes html, 'class="sysml-failed"', c[:name]
          assert_includes html, Macros.escape(warnings[0].message), c[:name]
        end
      end

      def test_the_block_macro_parses_each_body
        html, warnings = render("sysml-rep::[adoc]", "R::Manual")
        assert_includes html, '<div class="openblock sysml-rep">'
        # The macro inside describes the body's element, unlinked on its
        # own page (MC-18); the "a < b" is escaped text.
        assert_includes html, "<p>The torque is Manual's own, a &lt; b.</p>"
        assert_includes html, "<p>first</p>"
        assert_includes html, "<p>second</p>"
        assert_includes html, "<p>Another paragraph.</p>"
        assert_empty warnings
        # The language may be quoted.
        html, _w = render(%(sysml-rep::["adoc"]), "R::Manual")
        assert_includes html, "<p>first</p>"
      end

      def test_the_block_macro_names_the_bodys_element
        html, _w = render("sysml-rep::Manual[adoc]", "R::Engine")
        # The sysml-name inside describes the body's element, so "The
        # torque is Manual's own." stays unlinked on Engine's page.
        assert_includes html, "<p>The torque is Manual's own, a &lt; b.</p>"
        refute_includes html, "<a href"
      end

      def test_the_block_macro_shows_the_inherited_body
        html, _w = render("sysml-rep::[adoc]", "R::e")
        # Engine's adoc body, the nearest inherited one, parsed; the
        # sysml-rep:[md] inside shows Engine's md body for e.
        assert_includes html, "<p>The engine. Marked: <strong>bold</strong> and <em>em</em> and a &lt; b.</p>"
      end

      def test_the_block_macro_errors
        cases = [
          { name: "no language", page: "R::Engine", src: "sysml-rep::Engine[]",
            want: "R::Engine: sysml-rep::Engine[]: no language named" },
          { name: "no representation own or inherited", page: "R::Engine", src: "sysml-rep::Engine[ocl]",
            want: 'R::Engine: sysml-rep::Engine[ocl]: R::Engine has no representation in language "ocl"' },
          { name: "unknown element", page: "R::Engine", src: "sysml-rep::Nothing[adoc]",
            want: %q{R::Engine: sysml-rep::Nothing[adoc]: the model has no element named "Nothing"} }
        ]
        cases.each do |c|
          html, warnings = render(c[:src], c[:page])
          assert_equal 1, warnings.length, c[:name]
          assert_match(/#{Regexp.escape(c[:want])}/, warnings[0].to_s, c[:name])
          assert_includes html, "<div class=\"sysml-failed\">", c[:name]
        end
      end
    end
  end
end
