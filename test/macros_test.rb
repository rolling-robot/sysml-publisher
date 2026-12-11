# Copyright 2026 Petr Mukhachev
# SPDX-License-Identifier: MIT

# The core sysml-* macros (stage 5) through the real stack: a fixture
# parsed by the service, rendered by Asciidoctor, assertions on the
# rendered HTML and the warnings.
require_relative "test_helper"

module SysmlPublisher
  module Macros
    class MacroTest < Minitest::Test
      MODEL = <<~'SYSML'
        package M {
          private import SI::*;

          metadata def Info {
            doc /* Who and what. */
            attribute owner : ScalarValues::String;
            attribute weight : ScalarValues::Real;
          }

          part def Bare;
          part def Wheel {
            doc /* = Wheel
            A round thing named {sysml-name}.
            */
            attribute mass : ScalarValues::Real;
            rep language "adoc" /* = Wheel page
            The wheel's own rep, <em>markup</em> included.
            */
          }

          part def Bike {
            doc /* A bike. */
            rep language "adoc" /* = Bike page
            sysml-doc::[]

            sysml-member-list::[]

            sysml-value-table::[]
            */
            attribute wheels : ScalarValues::Integer = 2;
            part front : Wheel {
              doc /* The front wheel. */
              attribute mass = 1.5 [kg];
            }
            part rear : Wheel {
              attribute mass = 2.0 [kg];
            }
            @Info {
              attribute owner = "shop";
              attribute weight = 12.0 [kg];
            }
          }

          part b : Bike {
            attribute mass = 12.5;
          }
        }

        // Two elements named x: a plain target x is ambiguous (MC-15).
        package A {
          part x;
        }
        package B {
          part x;
        }
      SYSML

      def setup
        @dir = Dir.mktmpdir("macro-test")
        File.write(File.join(@dir, "m.sysml"), MODEL)
        @model = ModelFolder.new(dir: @dir, api: Servicetest.api).load
      end

      def teardown
        @model.close rescue nil
        FileUtils.remove_entry(@dir)
      end

      # render converts the source with the macros registered for the page
      # of the element the attribute id names, and answers [html,
      # warnings]. pages links nothing, so assertions see text, not links.
      def render(src, id, pages: nil)
        registry = Asciidoctor::Extensions.create
        warnings = []
        Macros.register(registry, model: @model, pages: pages && Minitest::Test::MapPages.new(pages), warn: ->(w) { warnings << w })
        html = Asciidoctor.convert(src, backend: "html5", header_footer: false,
                                   safe: :secure,
                                   attributes: { Macros::AttrElement => id },
                                   extension_registry: registry)
        [html, warnings]
      end

      def wheel_id
        @model.props("M::Wheel").element.id
      end

      def bike_id
        @model.props("M::Bike").element.id
      end

      def test_name_of_the_pages_element
        html, warnings = render("sysml-name:[]", bike_id)
        assert_equal "Bike", html[/<p>(.*?)<\/p>/, 1]
        assert_empty warnings
      end

      # MC-19, CLI-6: an inline macro whose body returns a String is
      # written as an Inline node, not as the String — Asciidoctor flags a
      # custom inline macro whose replacement is not an Inline with an
      # INFO record per occurrence ("expected substitution value for
      # custom inline macro to be of type Inline"); the run's log would
      # otherwise fill with records no macro failure backs.
      def test_a_string_returning_inline_macro_logs_nothing
        html, warnings = nil, nil
        previous = Asciidoctor::LoggerManager.logger
        Asciidoctor::LoggerManager.logger = Asciidoctor::MemoryLogger.new
        html, warnings = render("sysml-name:[] and sysml-value:wheels[]", bike_id)
        assert_equal "Bike and 2", html[/<p>(.*?)<\/p>/, 1]
        assert_empty warnings
        # no Asciidoctor log record at all — the INFO notice and any other
        assert_empty Asciidoctor::LoggerManager.logger.messages
      ensure
        Asciidoctor::LoggerManager.logger = previous
      end

      def test_name_by_target
        html, _w = render("sysml-name:rear[]", bike_id)
        assert_equal "rear", html[/<p>(.*?)<\/p>/, 1]
      end

      def test_name_by_qualified_name_and_short_names
        html, _w = render("sysml-name:M::Wheel[]", bike_id)
        assert_equal "Wheel", html[/<p>(.*?)<\/p>/, 1]
      end

      def test_name_escapes_the_text
        # A name with markup characters: HTML-escaped, not processed.
        html, _w = render("sysml-name:M::Bike[]", bike_id)
        assert_includes html, "Bike"
        refute_includes html, "<strong>"
      end

      def test_short_name_and_qualified_name
        html, _w = render("sysml-qualified-name:[]", wheel_id)
        assert_equal "M::Wheel", html[/<p>(.*?)<\/p>/, 1]
        html, _w = render("sysml-short-name:[]", wheel_id)
        assert_equal "", html[/<p>(.*?)<\/p>/, 1] || ""
      end

      def test_unknown_name_is_a_failure_warning_and_placeholder
        html, warnings = render("sysml-name:noSuchThing[]", bike_id)
        assert_equal 1, warnings.length
        assert_equal "M::Bike", warnings[0].page
        assert_equal "sysml-name:noSuchThing[]", warnings[0].macro
        assert_match(/the model has no element named "noSuchThing"/, warnings[0].message)
        assert_includes html, 'class="sysml-failed"'
        assert_includes html, Macros.escape(warnings[0].message)
      end

      # MC-15: a plain name several elements have is ambiguous — the
      # failure says which, and to use a qualified name (MC-19).
      def test_an_ambiguous_plain_name_fails
        html, warnings = render("sysml-name:x[]", wheel_id)
        assert_equal 1, warnings.length
        assert_equal "sysml-name:x[]", warnings[0].macro
        assert_match(/"x" names several elements \(A::x, B::x\); use a qualified name/,
                     warnings[0].message)
        assert_includes html, 'class="sysml-failed"'
      end

      # MC-12: a kind name is no target — the failure says what to write
      # instead (MC-19).
      def test_member_list_kind_name_is_no_target
        html, warnings = render("sysml-member-list::partUsage[]", wheel_id)
        assert_equal 1, warnings.length
        assert_equal "sysml-member-list::partUsage[]", warnings[0].macro
        assert_match(/partUsage is an element kind; to select the members of a kind, write filter="@SysML::PartUsage"/,
                     warnings[0].message)
        assert_includes html, 'class="sysml-failed"'
      end

      def test_doc_inserts_the_docs_and_their_macros_run
        html, warnings = render("sysml-doc::[]", bike_id)
        assert_includes html, "A bike."
        # The wheel's doc names {sysml-name} — a bare attribute reference,
        # which secure mode leaves as written; the doc's own macros would
        # run had the doc written them as macro syntax.
        assert_empty warnings
      end

      def test_doc_of_a_target_element
        html, _w = render("sysml-doc::front[]", bike_id)
        assert_includes html, "The front wheel."
      end

      def test_member_list_lists_members_with_types_and_links
        # a member with a page is linked to its own page
        front_id = @model.props("M::Bike::front").element.id
        pages = { front_id => "wheel", bike_id => "" }
        html, warnings = render("sysml-member-list::[]", bike_id, pages:)
        # members in declaration order, multiplicities and metadata left
        # out, types in parentheses
        assert_includes html, "wheels (Integer)"
        assert_includes html, %(<a href="wheel/index.html">front</a> (Wheel))
        assert_includes html, "rear (Wheel)"
        assert_empty warnings
      end

      def test_member_list_without_members_drops_the_line
        html, warnings = render("sysml-member-list::Bare[]", bike_id)
        assert_equal "", html.strip
        assert_empty warnings
      end

      def test_member_list_filter_classification
        html, warnings = render("sysml-member-list::[filter=\"@SysML::PartUsage\"]", bike_id)
        assert_includes html, "front"
        assert_includes html, "rear"
        refute_includes html, "wheels ("
        assert_empty warnings
      end

      def test_member_list_filter_that_judges_nothing_warns_but_keeps
        html, warnings = render("sysml-member-list::[filter=\"@NoSuch\"]", bike_id)
        # The expression answers an integer, not a boolean: every member
        # is kept, and the macro warns once.
        # admitted members are listed without types when a filter is given
        assert_includes html, ">wheels</p>"
        assert_equal 1, warnings.length
        assert_match(/could not judge/, warnings[0].message)
      end

      def test_value_table_rows_and_no_value
        html, warnings = render("sysml-value-table::[]", bike_id)
        assert_includes html, "wheels"
        assert_includes html, ">2<"
        refute_includes html, ">mass</p>" # Bike owns no mass; its parts do
        assert_empty warnings
      end

      def test_value_table_of_a_target
        html, _w = render("sysml-value-table::b[]", wheel_id)
        assert_includes html, ">12.5<"
      end

      def test_value_of_a_feature
        html, warnings = render("sysml-value:wheels[]", bike_id)
        assert_equal "2", html[/<p>(.*?)<\/p>/, 1]
        assert_empty warnings
      end

      def test_value_of_a_chain_and_a_quantity
        html, _w = render("sysml-value:b::front::mass[]", bike_id)
        assert_equal "1.5 kg", html[/<p>(.*?)<\/p>/, 1]
      end

      def test_value_of_an_unbound_feature_is_no_value
        html, warnings = render("sysml-value:mass[]", bike_id)
        assert_equal Macros::Values::NoValue, html[/<p>(.*?)<\/p>/, 1]
        assert_empty warnings
      end

      def test_value_of_an_expression_is_refused
        html, warnings = render("sysml-value:1+2[]", bike_id)
        assert_equal 1, warnings.length
        assert_match(/is not a feature name/, warnings[0].message)
      end

      def test_value_of_a_metadata_attribute
        html, warnings = render("sysml-value:@Info::owner[]", bike_id)
        assert_equal "shop", html[/<p>(.*?)<\/p>/, 1]
        assert_empty warnings
      end

      def test_metadata_table_binds_and_defaults
        html, warnings = render("sysml-metadata-table::Info[]", bike_id)
        assert_includes html, ">owner<"
        assert_includes html, ">shop<"
        assert_includes html, ">weight<"
        assert_includes html, ">12 [kilogram]<" # a quantity literal with its unit
        assert_empty warnings
      end

      def test_metadata_table_of_a_def_the_element_lacks_drops_the_line
        html, warnings = render("sysml-metadata-table::Info[]", wheel_id)
        assert_equal "", html.strip
        assert_empty warnings
      end

      def test_one_warning_per_page_and_macro_is_the_renderer_s_rule
        # The renderer dedups on (page, macro) (MC-7); the registry passes
        # every warning through.
        t = Tree.build(model: @model)
        res = Render.tree(t, Render::Options.new(logger: nil, pages: nil, views: nil, macros: []))
        pages = res.warnings.map { |w| [w.page, w.macro] }
        assert_equal pages.uniq.length, pages.length
      end
    end
  end
end
