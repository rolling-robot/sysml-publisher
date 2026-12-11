# Copyright 2026 Petr Mukhachev
# SPDX-License-Identifier: MIT

# MC-18: every link a macro makes to a page is an Asciidoctor anchor
# node carrying the element it leads to, converted by the output's
# converter — html5 writes <a href>, and another output writes its own.
require_relative "test_helper"

module SysmlPublisher
  module Macros
    class LinksTest < Minitest::Test
      # A converter for a "wiki" backend: a link that carries AttrLink
      # becomes a <page-link>, the markup a wiki engine would need;
      # everything else is the built-in html5 output.
      class WikiConverter < Asciidoctor::Converter::Base
        register_for "wiki"

        def initialize(backend, opts = {})
          super
          @base = Asciidoctor::Converter.for("html5").new("html5", {})
        end

        def convert(node, transform = nil, opts = {})
          if node.node_name == "inline_anchor" && node.attr(Macros::AttrLink)
            %(<page-link to="#{node.attr(Macros::AttrLink)}">#{node.text}</page-link>)
          else
            @base.convert(node, transform || node.node_name, opts)
          end
        end
      end

      MODEL = <<~'SYSML'
        package V {
          part def Wheel {
            doc /* A wheel. */
          }
          part def Car {
            doc /* A car. */
            part w : Wheel {
              doc /* The wheel. */
            }
          }
        }
      SYSML

      def setup
        @dir = Dir.mktmpdir("links-test")
        File.write(File.join(@dir, "v.sysml"), MODEL)
        @model = ModelFolder.new(dir: @dir, api: Servicetest.api).load
      end

      def teardown
        @model.close rescue nil
        FileUtils.remove_entry(@dir)
      end

      def id(qualified_name)
        @model.props(qualified_name).element.id
      end

      # convert converts src on the Car page with the wiki backend, the
      # Wheel page the only other page.
      def convert(src)
        registry = Asciidoctor::Extensions.create
        Macros.register(registry, model: @model,
                        pages: Minitest::Test::MapPages.new({ id("V::Car") => "car", id("V::Wheel") => "wheel",
                                                              id("V::Car::w") => "car/w" }),
                        warn: ->(_w) {})
        Asciidoctor.convert(src, backend: "wiki", header_footer: false, safe: :secure,
                            attributes: { Macros::AttrElement => id("V::Car") },
                            extension_registry: registry)
      end

      def test_links_are_written_by_the_converter
        cases = [
          # the text macros link the element's page
          ["sysml-name", "sysml-name:Wheel[]", %(<page-link to="#{id("V::Wheel")}">Wheel</page-link>)],
          # a member list links each pageable member
          ["sysml-member-list", "sysml-member-list::[]", %(<page-link to="#{id("V::Car::w")}">w</page-link>)],
          # a link to a URL is no page link
          ["url", "https://example.org[elsewhere]", '<a href="https://example.org">elsewhere</a>']
        ]
        cases.each do |(name, src, want)|
          html = convert(src)
          assert_includes html, want, name
        end
      end
    end
  end
end
