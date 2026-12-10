# Copyright 2026 Petr Mukhachev
# SPDX-License-Identifier: MIT

# sysml-catalog through the real stack, over the Go suite's catalog
# fixture; the expectations are its // notes and tests.
require_relative "test_helper"

module SysmlPublisher
  module Macros
    class CatalogTest < Minitest::Test
      def setup
        @model = ModelFolder.new(dir: File.join(Minitest::Test::FIXTURES, "catalog"),
                                 api: Servicetest.api).load
        # The pages the fixture's elements have: the package Catalog (the
        # owner of the documented elements), tcp, and the views.
        @pages = { id("Catalog") => "Catalog",
                   id("Catalog::Protocols::tcp") => "Catalog/Protocols/tcp" }
        %w[protocolCatalog protocolCatalogDeep emptyCatalog noExpose noFilter
           notAView subCatalog otherCatalog mixedCatalog].each do |name|
          @pages[id("Catalog::#{name}")] = "Catalog/#{name}"
        end
      end

      def teardown
        @model.close rescue nil
      end

      def id(qualified_name)
        @model.props(qualified_name).element.id
      end

      # convert converts src on the page at the qualified name, answering
      # [html, warnings].
      def convert(src, page)
        ad_registry = Asciidoctor::Extensions.create
        warnings = []
        Macros.register(ad_registry, model: @model,
                        pages: Minitest::Test::MapPages.new(@pages), warn: ->(w) { warnings << w })
        html = Asciidoctor.convert(src, backend: "html5", header_footer: false, safe: :secure,
                                   attributes: { Macros::AttrElement => id(page) },
                                   extension_registry: ad_registry)
        [html, warnings]
      end

      TH_RX = %r{<th class="tableblock[^"]*">(.*?)</th>}.freeze
      TD_RX = %r{<td class="tableblock[^"]*">(.*?)</td>}.freeze

      # cell_text strips the inner <p> and <span> wrappers and link markup
      # to the visible text of a table cell.
      def cell_text(s)
        s = s.sub(%r{<p class="tableblock">}, "")
        s = s.sub(%r{(<span class="no-value">)(.*?)(</span>)}, '\2')
        s = s.sub(%r{<a href="[^"]*">(.*?)</a>}, '\1')
        s.gsub("</p>", "")
      end

      # catalog_of is the table the macro put in on the page's page as a
      # header row and data rows; nil when the macro line was dropped.
      def catalog_of(src, page)
        html, warnings = convert(src, page)
        return [nil, nil, warnings] unless html.include?('<table class="tableblock')

        ths = html.scan(TH_RX)
        h = ths.map { |(t)| cell_text(t).strip }
        cells = html.scan(TD_RX)
        cols = h.length
        rows = []
        (0...cells.length).step(cols) do |i|
          rows << (0...cols).map { |j| cell_text(cells[i + j][0]).strip }
        end
        [h, rows, warnings]
      end

      # The expected catalogs are the // notes in the fixture.
      def test_the_catalogs
        cases = [
          # protocolCatalog: expose Protocols::*, filter @LogicalProtocolMetadata.
          ["Catalog::protocolCatalog", ["Name", "priority", "Description"],
           [["tcp", "1", "alpha"], ["udp", "(no value)", "none"]]],
          # protocolCatalogDeep: expose Protocols::** reaches inner.
          ["Catalog::protocolCatalogDeep", ["Name", "priority", "Description"],
           [["tcp", "1", "alpha"], ["udp", "(no value)", "none"], ["inner", "(no value)", "beta"]]],
          # emptyCatalog: nothing exposed carries the metadata; line dropped.
          ["Catalog::emptyCatalog", nil, nil],
          # mixedCatalog: three exposes — Protocols::* (tcp, udp), Empty::*
          # (members without the metadata, no rows) and Protocols::group::**
          # (inner) — unioned in statement order, each element once.
          ["Catalog::mixedCatalog", ["Name", "priority", "Description"],
           [["tcp", "1", "alpha"], ["udp", "(no value)", "none"], ["inner", "(no value)", "beta"]]]
        ]
        cases.each do |(page, header, rows)|
          h, r, warnings = catalog_of("sysml-catalog::[]", page)
          assert_empty warnings, page
          assert_equal header, h, page
          assert_equal rows, r, page
        end
      end

      # The Name cell of an element with a page links to it; one without a
      # page does not (MC-18).
      def test_the_name_links
        html, warnings = convert("sysml-catalog::[]", "Catalog::protocolCatalog")
        assert_empty warnings
        assert_includes html, %(<a href="../Protocols/tcp/index.html">tcp</a>)
        udp_cell = html.scan(TD_RX).map(&:first).find { |t| cell_text(t).include?("udp") }
        assert udp_cell
        refute_includes udp_cell, "<a "
      end

      # The target form: the view the target names is catalogued where the
      # macro is written, with the same table the view's page shows; a
      # view typed by a specializing view definition is a catalog too.
      def test_the_target
        header = ["Name", "priority", "Description"]
        rows = [["tcp", "1", "alpha"], ["udp", "(no value)", "none"]]
        cases = [
          ["another page, by name", "Catalog::notAView", "sysml-catalog::protocolCatalog[]"],
          ["another page, by qualified name", "Catalog::notAView", "sysml-catalog::Catalog::protocolCatalog[]"],
          ["own page", "Catalog::protocolCatalog", "sysml-catalog::protocolCatalog[]"],
          ["typed through a specializing definition", "Catalog::notAView", "sysml-catalog::subCatalog[]"]
        ]
        cases.each do |(name, page, src)|
          h, r, warnings = catalog_of(src, page)
          assert_empty warnings, name
          assert_equal header, h, name
          assert_equal rows, r, name
        end
      end

      # The target's failure cases (MC-19): a name that is no view, an
      # unknown name and a view typed by something other than GridView
      # each leave a placeholder and a warning; so does the context
      # element, when the page's view is not typed by GridView.
      def test_the_target_errors
        not_typed = "the view Catalog::otherCatalog is not typed by #{GRID_VIEW_DEF}; " \
                    "a catalog is a GridView's exposed elements"
        cases = [
          ["target names a part", "Catalog::notAView", "sysml-catalog::plain[]",
           "Catalog::notAView: sysml-catalog::plain[]: Catalog::Protocols::plain is a PartUsage, not a view"],
          ["target names no element", "Catalog::notAView", "sysml-catalog::nosuch[]",
           'Catalog::notAView: sysml-catalog::nosuch[]: the model has no element named "nosuch"'],
          ["target names a view GridView does not type", "Catalog::notAView", "sysml-catalog::otherCatalog[]",
           "Catalog::notAView: sysml-catalog::otherCatalog[]: #{not_typed}"],
          ["the page's view GridView does not type", "Catalog::otherCatalog", "sysml-catalog::[]",
           "Catalog::otherCatalog: sysml-catalog::[]: #{not_typed}"]
        ]
        cases.each do |(name, page, src, want)|
          html, warnings = convert(src, page)
          assert_equal 1, warnings.length, name
          assert_equal want, warnings[0].to_s, name
          assert_includes html, '<div class="sysml-failed">', name
        end
      end

      # The failure cases (MC-19): a page that is not a view, a view with
      # no expose and a view with no filter each leave a placeholder and a
      # warning.
      def test_the_errors
        cases = [
          ["page is not a view", "Catalog::notAView",
           "Catalog::notAView: sysml-catalog::[]: the element Catalog::notAView is a PartUsage, " \
           "not a view; a catalog is a view's exposed elements"],
          ["no expose", "Catalog::noExpose",
           "Catalog::noExpose: sysml-catalog::[]: this view exposes nothing"],
          ["no filter", "Catalog::noFilter",
           "Catalog::noFilter: sysml-catalog::[]: this view has no element filter"]
        ]
        cases.each do |(name, page, want)|
          html, warnings = convert("sysml-catalog::[]", page)
          assert_equal 1, warnings.length, name
          assert_equal want, warnings[0].to_s, name
          assert_includes html, '<div class="sysml-failed">', name
        end
      end
    end
  end
end
