# Copyright 2026 Petr Mukhachev
# SPDX-License-Identifier: MIT

# sysml-value-table (MC-34) and sysml-value's composite and metadata
# forms (MC-14) through the real stack, over the Go suite's value-table
# fixture; the // notes state the expected rows.
require_relative "test_helper"

module SysmlPublisher
  module Macros
    class ValuesTest < Minitest::Test
      def setup
        @model = ModelFolder.new(dir: File.join(FIXTURES, "value-table"),
                                 api: Servicetest.api).load
        @tree = Tree.build(model: @model)
      end

      def teardown
        @model.close rescue nil
      end

      def id(qualified_name)
        @model.props(qualified_name).element.id
      end

      # convert converts src on the page of the qualified name (or the
      # page_id given), with the tree as Pages, so links are the site's;
      # answers [html, warnings].
      def convert(src, page, page_id: nil)
        registry = Asciidoctor::Extensions.create
        warnings = []
        Macros.register(registry, model: @model, pages: @tree, warn: ->(w) { warnings << w })
        html = Asciidoctor.convert(src, backend: "html5", header_footer: false,
                                   safe: :secure,
                                   attributes: { Macros::AttrElement => page_id || id(page) },
                                   extension_registry: registry)
        [html, warnings]
      end

      TH_RX = %r{<th class="tableblock[^"]*">(.*?)</th>}.freeze
      TD_RX = %r{<td class="tableblock[^"]*">(.*?)</td>}.freeze

      # cell_text strips the link markup and the no-value span, to a
      # cell's visible text.
      def cell_text(s)
        s = s.sub("<p class=\"tableblock\">", "").sub("</p>", "")
        s = s.sub(/<span class="no-value">(.*?)<\/span>/, '\1')
        s.sub(/<a href="[^"]*">(.*?)<\/a>/, '\1')
      end

      # table_of is the macro's table as "name = value" strings, nil when
      # the macro line was dropped.
      def table_of(src, page, page_id: nil)
        html, warnings = convert(src, page, page_id:)
        return [nil, warnings] unless html.include?('<table class="tableblock')

        cells = html.scan(TD_RX)
        rows = []
        (0...cells.length).step(2) do |i|
          rows << "#{cell_text(cells[i][0]).strip} = #{cell_text(cells[i + 1][0]).strip}"
        end
        [rows, warnings]
      end

      # MC-34, MC-14: the element's own attributes first, then those it
      # inherits through its general types nearest first, each once — a
      # redefinition replaces the attribute it redefines, transitively —
      # each value evaluated with the element as subject and shown as
      # sysml-value shows one; a composite value as [composite] with a
      # warning, no value as (no value); the name of a documented
      # attribute links to its page.
      def test_the_tables
        pump_rows = [
          "mass = 7.5 kg",
          "flowRate = 2.5",
          "label = P-1",
          "ok = true",
          "level = Level::low",
          "size = #{Values::CompositeText}",
          "caption = a&lt;b",
          "a*b*&#43;&#43;&#43;c = 1",
          "Unnamed = #{Values::NoValue}",
          "power = 0 W",
          "note = base"
        ]
        cases = [
          # own attributes first, then the inherited ones, one mass row
          ["VT::Pump", "sysml-value-table::[]", pump_rows,
           "VT::Pump: sysml-value-table::[]: size is composite; shown as [composite]"],
          # a usage redefines through the chain: one mass row, its value
          ["VT::custom", "sysml-value-table::[]",
           ["mass = 8 kg"] + pump_rows.drop(1),
           "VT::custom: sysml-value-table::[]: size is composite; shown as [composite]"],
          ["VT::Base", "sysml-value-table::[]",
           ["mass = 5 kg", "power = 0 W", "note = base"], ""],
          ["VT::Empty", "sysml-value-table::[]", nil, ""],
          # an unnamed element evaluates by its element id (§13, 6)
          [nil, "sysml-value-table::[]", ["weight = 3"], ""]
        ]
        cases.each do |(page, src, want_rows, want_warning)|
          # a nil page is the unnamed element's page, by dir
          page_id = page ? id(page) : @tree.pages.find { |n| n.dir == "VT/unnamed-1" }.id
          rows, warnings = table_of(src, page, page_id:)
          assert_equal want_rows, rows, page.to_s
          if want_warning.empty?
            assert_empty warnings, page
          else
            assert_equal 1, warnings.length, page
            assert_equal want_warning, warnings[0].to_s, page
          end
        end
        # MC-18: the name of a documented attribute links to its page,
        # relative to the page the table is on; the unnamed one does not.
        html, = convert("sysml-value-table::[]", "VT::Pump")
        assert_includes html, 'href="../Base/note/index.html"'
        unnamed = html.scan(TD_RX).map(&:first).find { |c| c.include?("Unnamed") }
        refute_includes unnamed, "<a "
      end

      # MC-34: the filter attribute is judged per row by the same
      # evaluator a filter condition runs; a row it cannot judge is kept
      # and reported in the same warning.
      def test_the_filter
        cases = [
          # the attribute annotated @graded
          ["VT::Pump", 'sysml-value-table::[filter="@VT::graded"]', ["flowRate = 2.5"], ""],
          # no row's metaclass conforms: the line is dropped
          ["VT::Pump", 'sysml-value-table::[filter="@SysML::ReferenceUsage"]', nil, ""],
          # the service cannot judge it: every row kept, one warning
          ["VT::Pump", 'sysml-value-table::[filter="@VT::nothing"]',
           ["mass = 7.5 kg", "flowRate = 2.5", "label = P-1", "ok = true", "level = Level::low",
            "size = [composite]", "caption = a&lt;b", "a*b*&#43;&#43;&#43;c = 1",
            "Unnamed = (no value)", "power = 0 W", "note = base"],
           "VT::Pump: sysml-value-table::[filter=@VT::nothing]: size is composite; shown as [composite]; " \
           "the filter could not judge any table row: evaluation failed: filter condition " \
           "cannot be evaluated: the metadata type VT::nothing does not resolve"]
        ]
        cases.each do |(page, src, want_rows, want_warning)|
          rows, warnings = table_of(src, page)
          assert_equal want_rows, rows, src
          assert_equal 1, warnings.length, src unless want_warning.empty?
          assert_equal want_warning, warnings[0].to_s, src unless want_warning.empty?
        end
      end

      # MC-19, MC-15, MC-12: a target naming no element, a kind name and
      # an ambiguous plain name each fail the macro with a placeholder
      # and a warning saying what is wrong.
      def test_the_target_errors
        cases = [
          ["VT::Pump", "sysml-value-table::Nothing[]",
           'VT::Pump: sysml-value-table::Nothing[]: the model has no element named "Nothing"'],
          ["VT::Pump", "sysml-value-table::partUsage[]",
           'VT::Pump: sysml-value-table::partUsage[]: the model has no element named "partUsage"; ' \
           "partUsage is an element kind; a value table lists an element's attributes, not a kind"],
          ["VT::Pump", "sysml-value-table::x[]",
           'VT::Pump: sysml-value-table::x[]: "x" names several elements (VT::A::x, VT::B::x); use a qualified name']
        ]
        cases.each do |(page, src, want)|
          html, warnings = convert(src, page)
          assert_equal 1, warnings.length, src
          assert_equal want, warnings[0].to_s, src
          assert_includes html, '<div class="sysml-failed">', src
        end
      end

      # MC-14: a composite value shows as [composite] with a warning.
      def test_value_of_a_composite_is_composite
        html, warnings = convert("sysml-value:size[]", "VT::Pump")
        assert_equal 1, warnings.length
        assert_equal "VT::Pump: sysml-value:size[]: size is composite; shown as #{Values::CompositeText}",
                     warnings[0].to_s
        assert_includes html, Values::CompositeText
      end
    end
  end
end
