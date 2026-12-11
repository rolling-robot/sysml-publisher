# Copyright 2026 Petr Mukhachev
# SPDX-License-Identifier: MIT

module SysmlPublisher
  module Macros
    # Name is the inline macro sysml-name:[<element>], replaced by an
    # element's name (MC-8): the page's element without a target, else the
    # element the target names (MC-15), such as sysml-name:Model::
    # AircraftPart[] or sysml-name:ap[]. A target may also name metadata
    # applied to an element and its attributes: sysml-name:@m[] gives the
    # metadata def's name (m), sysml-name:@m::owner[] the attribute's
    # (owner), for the page's element or, with a path before the @,
    # another one (wing::@m::owner).
    Name = "sysml-name"

    def self.register_name(reg)
      Registry.register_inline(reg.ad_registry, reg.env, Name, optional_target_rx(Name), [], nil,
                               lambda do |c|
                                 id = c.element.id
                                 id = Names.name_target(c.target, c.element, c.e) unless c.target.empty?
                                 text = c.e.names.name(id)
                                 # An unquoted phrase is written out verbatim, so
                                 # escape the text: SysML names may contain <, >
                                 # and &.
                                 c.e.link_to(c.parent, c.page.id, id, escape(text))
                               end)
    end

    # ShortName is the inline macro sysml-short-name:[<element>], replaced
    # by the short name of the page's element, or of the element the target
    # names (read as sysml-name reads it), or by nothing when it has none
    # (MC-11, MC-15).
    ShortName = "sysml-short-name"

    def self.register_short_name(reg)
      Registry.register_text(reg.ad_registry, reg.env, ShortName, ->(id) { reg.env.m.short_name(id) })
    end

    # QualifiedName is the inline macro sysml-qualified-name:[<element>],
    # replaced by the qualified name of the page's element, or of the
    # element the target names, read as sysml-name reads it (MC-9, MC-15).
    QualifiedName = "sysml-qualified-name"

    def self.register_qualified_name(reg)
      Registry.register_text(reg.ad_registry, reg.env, QualifiedName, ->(id) { reg.env.names.qualified_name(id) })
    end

    class Registry
      attr_reader :env, :ad_registry

      # register_text registers the inline macro name:[<element>],
      # replaced by text about an element: of_element gives it for the
      # element whose context the macro runs in (MC-2) when there is no
      # target, else for the element the target names, read by name_target
      # from that element (MC-15, MC-8). The text links to the element's
      # page, from the page being rendered (MC-18).
      def self.register_text(reg, env, name, of_element)
        register_inline(reg, env, name, Macros.optional_target_rx(name), [], nil,
                        lambda do |c|
                          id = c.element.id
                          id = Names.name_target(c.target, c.element, c.e) unless c.target.empty?
                          text = of_element.call(id)
                          c.e.link_to(c.parent, c.page.id, id, Macros.escape(text))
                        end)
      end
    end

    # Doc is the block macro sysml-doc::[<element>][], replaced by the doc
    # comments of the page's element, or of the element the target names
    # (read as sysml-name reads it), each parsed as AsciiDoc (MC-10,
    # MC-15). Macros in them describe the element the docs belong to.
    Doc = "sysml-doc"

    # DocRole is the role of the block the documentation is put in, for
    # styling.
    DocRole = "sysml-doc"

    def self.register_doc(reg)
      Registry.register_block(reg.ad_registry, reg.env, Doc, [], nil,
                              lambda do |c|
                                id, owner = c.element.id, c.element.qualified_name
                                unless c.target.empty?
                                  id = Names.name_target(c.target, c.element, c.e)
                                  owner = c.e.names.qualified_name(id)
                                end
                                docs = c.model.docs(id)
                                next nil if docs.empty? # nothing to insert; the macro line is dropped

                                block = Asciidoctor::Block.new(c.parent, :open, attributes: { "role" => DocRole })
                                # The macros in the docs describe the element the
                                # docs belong to (MC-10), carried on the block so
                                # pageElement's walk finds it before the
                                # document's.
                                block.set_attr(AttrElement, id, true)
                                docs.each do |doc|
                                  begin
                                    Macros.parse_content(block, doc)
                                  rescue StandardError => e
                                    raise Error, "parsing the doc of #{owner}: #{e.message}"
                                  end
                                end
                                block
                              end)
    end
  end
end
