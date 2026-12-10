# Copyright 2026 Petr Mukhachev
# SPDX-License-Identifier: MIT

module SysmlPublisher
  module Macros
    # Rep is the macro name of the inline macro sysml-rep:[<element>][<language>]
    # and the block macro sysml-rep::[<element>][<language>]: the body of the
    # textual representation in that language that the element owns, or, when
    # it owns none, the nearest one it inherits. The inline one inserts the
    # body read as inline AsciiDoc, its markup processed (MC-16); the block
    # one parses each body as AsciiDoc blocks (MC-27).
    Rep = "sysml-rep"

    # RepRole is the role of the open block the block macro's parsed
    # content is put in, for styling.
    RepRole = "sysml-rep"

    def self.register_rep(reg)
      # The inline form: the bodies joined, read as inline AsciiDoc with
      # the normal substitutions (subs=normal, MC-16).
      Registry.register_inline(reg.ad_registry, reg.env, Rep, optional_target_rx(Rep), ["language"],
                               ->(name, sep, target, attrs) { "#{name}#{sep}#{target}[#{Members.attr_language(attrs, 'language')}]" },
                               lambda do |c|
                                 bodies, id, = Macros.rep_bodies(c)
                                 text = bodies.join("\n")
                                 n = Asciidoctor::Inline.new(c.parent, :quoted, text, attributes: {})
                                 # The node carries the element's id, so the
                                 # macros in the body describe that element,
                                 # not the page's (MC-16).
                                 n.set_attr(AttrElement, id, true)
                                 # The substitutions run with the node as
                                 # their receiver, so an inline macro in the
                                 # body sees the node as its parent — the
                                 # context flows through the attribute
                                 # (MC-5, MC-16).
                                 n.apply_subs(text, Asciidoctor::Substitutors::NORMAL_SUBS)
                               end)
      # The block form: each body parsed as AsciiDoc blocks into one open
      # block of role sysml-rep (MC-27).
      Registry.register_block(reg.ad_registry, reg.env, Rep, ["language"],
                              ->(name, sep, target, attrs) { "#{name}#{sep}#{target}[#{Members.attr_language(attrs, 'language')}]" },
                              lambda do |c|
                                bodies, id, name = Macros.rep_bodies(c)
                                block = Asciidoctor::Block.new(c.parent, :open, attributes: { "role" => RepRole })
                                # The macros in the bodies describe the
                                # element the representations belong to,
                                # not the page's (MC-27).
                                block.set_attr(AttrElement, id, true)
                                bodies.each do |body|
                                  begin
                                    Macros.parse_content(block, body)
                                  rescue StandardError => e
                                    raise Error, "parsing the representation of #{name}: #{e.message}"
                                  end
                                end
                                block
                              end)
    end

    # rep_bodies reads the language attribute and the bodies of the
    # target's representations in it, own ones first, else the nearest
    # inherited (MC-16's and MC-27's read). It answers the bodies, the
    # element's id — whose body the macros in it describe — and its name
    # as read, for failure messages.
    def self.rep_bodies(c)
      language = Members.attr_language(c.attrs, "language")
      if language.empty?
        raise Error, "no language named; write sysml-rep:[<element>][<language>] (block: sysml-rep::[<element>][<language>])"
      end
      id, name = c.element.id, c.element.qualified_name
      unless c.target.empty?
        id = Names.name_target(c.target, c.element, c.e)
        name = c.e.names.qualified_name(id)
      end
      bodies = Members.element_reps(c.model, id, language)
      if bodies.empty?
        raise Error, "#{name} has no representation in language #{language.inspect}, own or inherited"
      end
      [bodies, id, name]
    end
  end
end
