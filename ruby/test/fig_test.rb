# Copyright 2026 Petr Mukhachev
# SPDX-License-Identifier: MIT

# sysml-fig through the real stack, over the Go suite's figs fixture; the
# expectations are its // notes and tests, the Mermaid source read exactly.
require_relative "test_helper"

module SysmlPublisher
  module Macros
    class FigTest < Minitest::Test
      def setup
        @model = ModelFolder.new(dir: File.join(Minitest::Test::FIXTURES, "figs"),
                                 api: Servicetest.api).load
        # The pages the fixture's elements have: a, its port p, and the top
        # package F. The figure of vehicle (the page the tests convert on)
        # links a's box and p's node to them, and the ixy figure's frame F
        # to F's page; vehicle itself is the page, so it is not linked.
        @pages = {}
        [["F", "F"], ["F::vehicle", "F/vehicle"], ["F::vehicle::a", "F/vehicle/a"],
         ["F::vehicle::a::p", "F/vehicle/a/p"]].each do |qn, dir|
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
      def convert(macro, page = "F::vehicle")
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

      # mermaid_of is the Mermaid source of the figure in converted HTML:
      # the pre's text, unescaped.
      def mermaid_of(html)
        m = html.match(%r{<pre class="mermaid">(.*?)</pre>}m)
        return "" unless m

        CGI.unescapeHTML(m[1])
      end

      # fig_source is the whole Mermaid source a figure of iface with body
      # is expected to be: the style frontmatter and the flowchart, no
      # title.
      def fig_source(iface, body)
        "---\n" + Mermaid::CONFIG +
          "---\n%% #{iface} — interconnection figure\nflowchart LR\n" + body
      end

      # cls is the class lines a figure ends with: one classDef per kind
      # and the class line naming the drawn boxes and stadium nodes.
      def cls(boxes, ports)
        "classDef figbox fill:#FFFFFF,stroke:#181818,color:#000000\n" \
          "class #{boxes.join(',')} figbox\n" \
          "classDef figport fill:#FFFFFF,stroke:#181818,color:#000000\n" \
          "class #{ports.join(',')} figport\n"
      end

      # The figures of the // notes in the fixture, on the page of vehicle:
      # the parts on the ends and between them and their common ancestor,
      # the end features, and the edges — one between the two ends of a
      # two-ended interface, one per end into the interface's node for one
      # with more; nothing else of the model.
      def test_the_figures
        b_i1 = <<BODY
  subgraph n0 ["`*«part»*
**vehicle**`"]
    direction LR
    subgraph n1 ["`*«part»*
<a href="a/index.html"><strong>a</strong></a>`"]
      direction LR
      n2("`*«port»*
<a href="a/p/index.html"><strong>p</strong></a>`")
    end
    subgraph n3 ["`*«part»*
**b**`"]
      direction LR
      n4("`*«port»*
**q**`")
    end
  end
  n2 === n4
  linkStyle 0 stroke-width:3px
BODY
        b_i2 = <<BODY
  subgraph n0 ["`*«part»*
**vehicle**`"]
    direction LR
    subgraph n1 ["`*«part»*
<a href="a/index.html"><strong>a</strong></a>`"]
      direction LR
      subgraph n2 ["`*«part»*
**sub**`"]
        direction LR
        n3("`*«port»*
**deep**`")
      end
    end
    subgraph n4 ["`*«part»*
**b**`"]
      direction LR
      n5("`*«port»*
**q**`")
    end
  end
  n3 === n5
  linkStyle 0 stroke-width:3px
BODY
        b_ixy = <<BODY
  subgraph n0 ["`*«package»*
<a href="../index.html"><strong>F</strong></a>`"]
    direction LR
    subgraph n1 ["`*«part»*
**px**`"]
      direction LR
      n2("`*«port»*
**p**`")
    end
    subgraph n3 ["`*«part»*
**py**`"]
      direction LR
      n4("`*«port»*
**p**`")
    end
  end
  n2 === n4
  linkStyle 0 stroke-width:3px
BODY
        b_a = <<BODY
  subgraph n0 ["`*«part»*
<a href="a/index.html"><strong>a</strong></a>`"]
    direction LR
    n1("`*«port»*
<a href="a/p/index.html"><strong>p</strong></a>`")
  end
  subgraph n2 ["`*«part»*
**b**`"]
    direction LR
    n3("`*«port»*
**q**`")
  end
  subgraph n4 ["`*«part»*
**c**`"]
    direction LR
    n5("`*«port»*
**s**`")
  end
  n6("`*«interface»*
**i3**`")
  n1 === n3
  linkStyle 0 stroke-width:3px
  n1 === n6
  linkStyle 1 stroke-width:3px
  n3 === n6
  linkStyle 2 stroke-width:3px
  n5 === n6
  linkStyle 3 stroke-width:3px
BODY
        b_g = <<BODY
  subgraph n0 ["`*«part»*
**g**`"]
    direction LR
    n1("`*«port»*
**t**`")
  end
BODY
        b_f = <<BODY
  subgraph n0 ["`*«part»*
**f**`"]
    direction LR
    n1("`*«port»*
**pf**`")
    n2("`*«port»*
**pb**`")
    subgraph n3 ["`*«part»*
**fa**`"]
      direction LR
      n4("`*«port»*
**pa**`")
    end
    n5("`*«interface»*
**if3**`")
  end
  n1 === n5
  linkStyle 0 stroke-width:3px
  n4 === n5
  linkStyle 1 stroke-width:3px
  n2 === n5
  linkStyle 2 stroke-width:3px
BODY
        b_i3 = <<BODY
  subgraph n0 ["`*«part»*
**vehicle**`"]
    direction LR
    subgraph n1 ["`*«part»*
<a href="a/index.html"><strong>a</strong></a>`"]
      direction LR
      n2("`*«port»*
<a href="a/p/index.html"><strong>p</strong></a>`")
    end
    subgraph n3 ["`*«part»*
**b**`"]
      direction LR
      n4("`*«port»*
**q**`")
    end
    subgraph n5 ["`*«part»*
**c**`"]
      direction LR
      n6("`*«port»*
**s**`")
    end
    n7("`*«interface»*
**i3**`")
  end
  n2 === n7
  linkStyle 0 stroke-width:3px
  n4 === n7
  linkStyle 1 stroke-width:3px
  n6 === n7
  linkStyle 2 stroke-width:3px
BODY
        b_d = <<BODY
  subgraph n0 ["`*«part»*
**d**`"]
    direction LR
    n1("`*«port»*
**pd**`")
    subgraph n2 ["`*«part»*
**da**`"]
      direction LR
      n3("`*«port»*
**pa**`")
    end
  end
  n1 === n3
  linkStyle 0 stroke-width:3px
BODY
        b_e = <<BODY
  subgraph n0 ["`*«part»*
**e**`"]
    direction LR
    n1("`*«port»*
**e1**`")
    n2("`*«port»*
**e2**`")
  end
  n1 === n2
  linkStyle 0 stroke-width:3px
BODY
        cases = [
          ["the parts on the ends", "i1", "F::vehicle::i1", b_i1 + cls(%w[n0 n1 n3], %w[n2 n4])],
          ["an end nested in a part", "i2", "F::vehicle::i2", b_i2 + cls(%w[n0 n1 n2 n4], %w[n3 n5])],
          ["ends in different packages", "ixy", "F::ixy", b_ixy + cls(%w[n0 n1 n3], %w[n2 n4])],
          ["a part and the parts an interface with three ends connects it to", "a", "F::vehicle::a",
           b_a + cls(%w[n0 n2 n4], %w[n1 n3 n5 n6])],
          ["a part on no interface", "g", "F::vehicle::g", b_g + cls(%w[n0], %w[n1])],
          ["a part whose n-ary connection it owns", "f", "F::vehicle::f",
           b_f + cls(%w[n0 n3], %w[n1 n2 n4 n5])],
          ["an interface with three ends", "i3", "F::vehicle::i3",
           b_i3 + cls(%w[n0 n1 n3 n5], %w[n2 n4 n6 n7])],
          ["a part and its own sub-part on an interface", "d", "F::vehicle::d",
           b_d + cls(%w[n0 n2], %w[n1 n3])],
          ["a part whose two own ports are on one interface", "e", "F::vehicle::e",
           b_e + cls(%w[n0], %w[n1 n2])]
        ]
        cases.each do |(name, target, iface, body)|
          html, warnings = convert("sysml-fig::#{target}[]")
          assert_empty warnings, name
          assert_equal fig_source(iface, body), mermaid_of(html), name
        end
      end

      # A resolvable target that is neither an interface nor a part leaves
      # the macro text where it was, no warning (MC-25).
      def test_a_resolvable_target_that_is_neither_echoes_the_macro
        cases = [
          ["a package", "sysml-fig::F[]"],
          ["an interface def", "sysml-fig::Itself[]"]
        ]
        cases.each do |(name, src)|
          html, warnings = convert(src)
          assert_empty warnings, name
          assert_includes html, %(<p class="sysml-fig-text">#{CGI.escapeHTML(src)}</p>), name
        end
      end

      # A target that names no element fails the macro (MC-19).
      def test_an_unknown_target_fails
        html, warnings = convert("sysml-fig::nope[]")
        assert_equal 1, warnings.length
        assert_equal 'F::vehicle: sysml-fig::nope[]: the model has no element named "nope"',
                     warnings[0].to_s
        assert_includes html, '<div class="sysml-failed">'
      end

      # A part without ports has nothing to figure: the macro fails
      # (MC-19).
      def test_a_part_without_ports_fails
        html, warnings = convert("sysml-fig::vehicle[]")
        assert_equal 1, warnings.length
        assert_equal "F::vehicle: sysml-fig::vehicle[]: has no ports; a figure needs at least one",
                     warnings[0].to_s
        assert_includes html, '<div class="sysml-failed">'
      end

      # A figure is a pass block the document's converter writes (MC-25):
      # html5 writes its pre verbatim, and the block carries AttrFig (what
      # the figure is of) and AttrMermaid (its source), so a converter for
      # another output can tell the figure and take the source.
      def test_the_figure_is_written_by_the_converter
        registry = Asciidoctor::Extensions.create
        Macros.register(registry, model: @model, pages: Minitest::Test::MapPages.new(@pages),
                        warn: ->(w) {})
        doc = Asciidoctor.load("sysml-fig::i1[]", backend: "html5", safe: :secure,
                               attributes: { Macros::AttrElement => id("F::vehicle") },
                               extension_registry: registry)
        blk = doc.blocks.first
        assert_equal :pass, blk.context
        assert_equal "F::vehicle::i1", blk.attr(Macros::AttrFig)
        assert_equal mermaid_of(Asciidoctor.convert("sysml-fig::i1[]", backend: "html5",
                                                    safe: :secure,
                                                    attributes: { Macros::AttrElement => id("F::vehicle") },
                                                    extension_registry: registry)),
                     blk.attr(Macros::AttrMermaid)
        assert_equal Figures.mermaid_text(blk), blk.attr(Macros::AttrMermaid)
        assert_nil Figures.mermaid_text(doc)
      end

      # common_ancestor is the deepest element every chain passes through.
      def test_common_ancestor
        cases = [
          ["a shared start", [%w[m v a], %w[m v b]], "v", true],
          ["a chain inside another", [%w[m v a], %w[m v a s]], "a", true],
          ["the chains are the same", [%w[m a], %w[m a]], "a", true],
          ["nothing shared", [%w[x a], %w[y b]], "", false],
          ["diverging at the start", [%w[x a], %w[y b], %w[x c]], "", false],
          ["one end only", [%w[m a]], "a", true]
        ]
        cases.each do |(name, chains, want, ok)|
          got, got_ok = Figures.common_ancestor(chains)
          assert_equal [want, ok], [got, got_ok], name
        end
      end

      # mermaid_label links a label whose element has a page: the name
      # line an anchor, an unnamed element's keyword line the anchor's
      # text. Every character the label's HTML or the Mermaid string reads
      # is escaped.
      def test_mermaid_label
        cases = [
          ["an unlinked label is markdown", "«port»", "p", "",
           "\"`*«port»*\n**p**`\""],
          ["a linked name", "«part»", "a", "a/index.html",
           "\"`*«part»*\n<a href=\"a/index.html\"><strong>a</strong></a>`\""],
          ["a linked unnamed element", "«port»", "", "a/p/index.html",
           "\"`<a href=\"a/p/index.html\"><em>«port»</em></a>`\""],
          ["a name with a backtick", "«part»", "a`b", "x.html",
           "\"`*«part»*\n<a href=\"x.html\"><strong>a&#96;b</strong></a>`\""],
          ["a name with a double quote", "«part»", 'a"b', "x.html",
           "\"`*«part»*\n<a href=\"x.html\"><strong>a&#34;b</strong></a>`\""]
        ]
        cases.each do |(name, kind, label, href, want)|
          assert_equal want, Mermaid.label(kind, label, href), name
        end
      end

      # A label carries the keyword and the name; a name with a backtick
      # or a double quote falls back to a double-quoted string,
      # HTML-escaped.
      def test_mermaid_string_and_fig_label
        cases = [
          ["an unnamed port", "«port»", "", "\"`*«port»*`\""],
          ["a named port", "«port»", "p", "\"`*«port»*\n**p**`\""],
          ["a name with a backtick", "«part»", "a`b", "\"*«part»*<br/>**a`b**\""],
          ["a name with a double quote", "«part»", 'a"b', "\"*«part»*<br/>**a&quot;b**\""],
          ["a name with a less-than", "«port»", "a<b", "\"*«port»*<br/>**a&lt;b**\""]
        ]
        cases.each do |(name, keyword, label, want)|
          assert_equal want, Mermaid.mermaid_string(Mermaid.fig_label(keyword, label)), name
        end
      end

      # keyword is the notation keyword of a metaclass.
      def test_keyword
        assert_equal "part", Figures.keyword("PartUsage")
        assert_equal "port", Figures.keyword("PortUsage")
        assert_equal "package", Figures.keyword("Package")
        assert_equal "connection", Figures.keyword("ConnectionUsage")
        assert_equal "interface", Figures.keyword("InterfaceUsage")
      end
    end
  end
end
