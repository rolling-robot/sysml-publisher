# Copyright 2026 Petr Mukhachev
# SPDX-License-Identifier: MIT

# The outside caller's view, as another Ruby program would write it: only
# public requires, the service helper (this module's own test wiring, not
# part of the API), a Hash as Pages, and the macros through Macros.register.
require_relative "test_helper"
require "cgi"

module SysmlPublisher
  module Macros
    class ExampleTest < Minitest::Test
      def setup
        @dir = File.join(Minitest::Test::FIXTURES, "external")
        @model = ModelFolder.new(dir: @dir, api: Servicetest.api).load
      end

      def teardown
        @model.close
      end

      def id(qualified_name)
        @model.props(qualified_name).element.id
      end

      # MC-19, MC-7: from another program, the macros fill in model data,
      # link through the host's pages, and a failing macro leaves a
      # placeholder and a warning while the conversion goes on.
      def test_the_macros_from_another_program
        registry = Asciidoctor::Extensions.create
        warnings = []
        Macros.register(registry, model: @model,
                        pages: Minitest::Test::MapPages.new({ id("Vehicles::Car") => "",
                                                              id("Vehicles::Wheel") => "wheel" }),
                        warn: ->(w) { warnings << w })

        src = "sysml-name:[] weighs sysml-value:mass[], on sysml-name:Wheel[]s.\n\n" +
              "sysml-member-list::[filter=\"@SysML::PartUsage\"]\n\n" +
              "Missing: sysml-name:Boat[]."
        html = Asciidoctor.convert(src, backend: "html5", header_footer: false, safe: :secure,
                                   attributes: { AttrElement => id("Vehicles::Car") },
                                   extension_registry: registry)
        assert_equal(
          "<div class=\"paragraph\">\n" +
          "<p>Car weighs 1200, on <a href=\"wheel/index.html\">Wheel</a>s.</p>\n" +
          "</div>\n" +
          "<div class=\"ulist sysml-member-list\">\n<ul>\n<li>\n<p>front</p>\n</li>\n<li>\n<p>rear</p>\n</li>\n</ul>\n</div>\n" +
          "<div class=\"paragraph\">\n" +
          "<p>Missing: <span class=\"sysml-failed\">sysml-name:Boat[]: the model has no element named &quot;Boat&quot;</span>.</p>\n" +
          "</div>", html)
        # one warning, naming page and macro, not the message's pages
        assert_equal 1, warnings.length
        assert_equal "Vehicles::Car", warnings[0].page
        assert_equal "sysml-name:Boat[]", warnings[0].macro
        assert_match(/the model has no element named "Boat"/, warnings[0].message)
      end

      # The slot MC-20's wrapper had: a macro of your own goes through the
      # same path as the built-ins — Registry.register_inline with the
      # registry's env — so it behaves like a sysml-* macro: the target
      # read as sysml-name reads it, links to the host's pages, and an
      # error leaves a placeholder and a warning (MC-19), not a failed
      # conversion.
      def test_a_macro_of_your_own
        registry = Asciidoctor::Extensions.create
        warnings = []
        macros = Macros.register(registry, model: @model,
                                 pages: Minitest::Test::MapPages.new({ id("Vehicles::Car") => "",
                                                                       id("Vehicles::Wheel") => "wheel" }),
                                 warn: ->(w) { warnings << w })

        macros.inline("my-mass") { |c|
          id = c.target.empty? ? c.element.id : c.name_target
          v = c.evaluate("mass")
          c.link_to(id, CGI.escapeHTML(Values.format_value(v).first))
        }

        html = Asciidoctor.convert("my-mass:[]", backend: "html5", header_footer: false, safe: :secure,
                                   attributes: { AttrElement => id("Vehicles::Car") },
                                   extension_registry: registry)
        assert_equal %(<div class="paragraph">\n<p>1200</p>\n</div>), html
        assert_empty warnings

        # a failure is a placeholder and a warning, the run goes on (MC-19)
        html = Asciidoctor.convert("my-mass:nothing[]", backend: "html5", header_footer: false, safe: :secure,
                                   attributes: { AttrElement => id("Vehicles::Car") },
                                   extension_registry: registry)
        assert_includes html, "sysml-failed"
        assert_equal 1, warnings.length
        assert_equal "my-mass:nothing[]", warnings[0].macro
      end
    end
  end
end
