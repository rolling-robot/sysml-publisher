# Copyright 2026 Petr Mukhachev
# SPDX-License-Identifier: MIT

module SysmlPublisher
  module Macros
    # Satisfies is the block macro sysml-satisfies::[<element>][], the
    # reverse of sysml-satisfied-by: a bullet list of the requirements the
    # element satisfies — every satisfy usage whose satisfier (the feature
    # written in its by) is the element, or, when the satisfy writes no
    # by, whose owner it is (`satisfy req;` in a part asserts the part)
    # (MC-32), each linked to its page (MC-18), followed by the
    # requirement's documentation as escaped plain text, shown by default
    # and left off by the doc=false attribute. With the rep attribute
    # (MC-33) an item's text is the requirement's representation instead,
    # and doc is overridden: ignored, a fallback item showing the
    # documentation, doc notwithstanding. Any element can satisfy, so the
    # target — the page's element without one, else the element the target
    # names (MC-15) — is not checked to be a requirement.
    Satisfies = "sysml-satisfies"
    SatisfiesRole = "sysml-satisfies"

    def self.register_satisfies(reg)
      Registry.register_block(reg.ad_registry, reg.env, Satisfies, %w[rep doc],
                              lambda do |name, sep, target, attrs|
                                parts = []
                                language = Members.attr_language(attrs, "rep")
                                parts << "rep=#{language}" unless language.empty?
                                doc = (attrs["doc"] || "").to_s.strip
                                parts << "doc=#{doc}" unless doc.empty?
                                attrs_text = parts.empty? ? "[]" : "[#{parts.join(', ')}]"
                                "#{name}#{sep}#{target}#{attrs_text}"
                              end,
                              lambda do |c|
                                rep = Members::RepItems.new(c.attrs)
                                show_doc = true
                                # Without rep the doc attribute says whether
                                # the documentation is shown; with rep it is
                                # overridden and ignored, doc=false included.
                                show_doc = Requirements.parse_satisfies_doc(c.attrs) unless rep.enabled?
                                id = c.element.id
                                id = Names.name_target(c.target, c.element, c.e) unless c.target.empty?
                                idx = c.e.reqs
                                list = Requirements.satisfies_list(c, idx.satisfied(id), show_doc, rep)
                                if (msg = rep.warning) != ""
                                  c.e.emit(Warning.of(c.page.qualified_name, c.macro, msg))
                                end
                                list
                              end)
    end

    module Requirements
      module_function

      # parse_satisfies_doc is the doc attribute of a sysml-satisfies
      # macro: the documentation is shown unless the attribute says false.
      # Named (doc=false) or the first positional one ([false]). Anything
      # else fails the macro (MC-19).
      def parse_satisfies_doc(attrs)
        s = (attrs["doc"] || "").to_s.strip.downcase
        case s
        when "", "true"
          true
        when "false"
          false
        else
          raise Error, "doc #{s.inspect} is not true or false"
        end
      end

      # satisfies_list builds the ulist: one item per requirement — with
      # the rep attribute its representation (MC-33), else its name linked
      # to its page when it has one and is not the page the macro is on
      # (MC-18), with the requirement's documentation after the name when
      # show_doc. No requirement, no list: the macro line is dropped
      # (MC-12).
      def satisfies_list(c, ids, show_doc, rep)
        return nil if ids.empty?

        list = Asciidoctor::List.new(c.parent, :ulist)
        list.update_attributes("role" => SatisfiesRole)
        ids.each do |id|
          text = ""
          from_rep = false
          if rep.enabled?
            text = rep.text(c.e, id)
            if text.empty?
              rep.missed
            else
              from_rep = true
            end
          end
          if text.empty?
            text = Macros.passthrough(satisfies_item(c, id, show_doc))
          end
          list << Members.add_item(list, id, text, from_rep)
        end
        list
      end

      # satisfies_item is one list item's text: the requirement's name,
      # linked (MC-18), a colon and its doc bodies when show_doc; the docs
      # alone when the requirement has no name; the name alone when it has
      # no docs or the doc attribute said false.
      def satisfies_item(c, id, show_doc)
        name = c.e.names.name(id)
        text = ""
        text = c.e.link_to(c.parent, c.page.id, id, Macros.escape(name)) unless name.empty?
        return text unless show_doc

        docs = c.model.docs(id)
        return text if docs.empty?

        out = +"#{text}"
        docs.each_with_index do |d, i|
          if i.zero? && !text.empty?
            out << ": "
          elsif i.positive?
            out << " "
          end
          out << Macros.escape(d)
        end
        out
      end
    end
  end
end
