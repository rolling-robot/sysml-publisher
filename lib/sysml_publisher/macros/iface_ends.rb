# Copyright 2026 Petr Mukhachev
# SPDX-License-Identifier: MIT

module SysmlPublisher
  module Macros
    # IfaceEnds is the block macro sysml-iface-ends::[<element>][],
    # replaced by a bullet list of the ends of an interface (or any
    # connection): each end's feature, engine.air, its segments linked to
    # their pages (MC-17). The source end comes first when there is one.
    # Without a target the page's element is used; a target is read as
    # sysml-name reads it (MC-8, MC-15). The attribute depth (named, or
    # the first positional one) shows the last depth segments of the
    # feature's qualified path, joined by " :: " (1: air, 2: engine ::
    # air), all the whole path (Model :: aircraft :: engine :: air). The
    # attribute name says how each segment is named: short (the default)
    # uses the element's short name when it has one, falling back to its
    # name; long always uses the name. Names are shown without single
    # quotes.
    IfaceEnds = "sysml-iface-ends"

    # IfaceEndsRole is the role of the list, for styling.
    IfaceEndsRole = "sysml-iface-ends"

    def self.register_iface_ends(reg)
      Registry.register_block(reg.ad_registry, reg.env, IfaceEnds, %w[rep depth],
                              lambda do |name, sep, target, attrs|
                                attrs_text = ""
                                language = Members.attr_language(attrs, "rep")
                                depth = Ends.attr(attrs, "depth")
                                nm = Ends.attr(attrs, "name")
                                if language != ""
                                  attrs_text = "[rep=#{language}"
                                  attrs_text += ", depth=#{depth}" unless depth.empty?
                                  attrs_text += ", name=#{nm}" unless nm.empty?
                                  attrs_text += "]"
                                elsif depth != ""
                                  attrs_text = "[depth=#{depth}]"
                                elsif nm != ""
                                  attrs_text = "[name=#{nm}]"
                                end
                                attrs_text = "[]" if attrs_text.empty?
                                "#{name}#{sep}#{target}#{attrs_text}"
                              end,
                              lambda do |c|
                                depth = Ends.parse_depth(Ends.attr(c.attrs, "depth"))
                                seg_name = Ends.parse_segment_name(Ends.attr(c.attrs, "name"))
                                id, name = c.element.id, c.element.qualified_name
                                unless c.target.empty?
                                  id = Names.name_target(c.target, c.element, c.e)
                                  name = c.e.names.qualified_name(id)
                                end
                                ends = Macros.connector_ends(c.e, id)
                                if ends.empty?
                                  raise Error, "#{name} has no ends; name an interface or connection"
                                end
                                rep = Members::RepItems.new(c.attrs)
                                list = Asciidoctor::List.new(c.parent, :ulist)
                                list.update_attributes("role" => IfaceEndsRole)
                                ends.each do |end_|
                                  text = ""
                                  # The item's element is the feature the
                                  # end connects: its path's leaf.
                                  leaf = ""
                                  from_rep = false
                                  if rep.enabled? && !end_.path.empty?
                                    leaf = end_.path.last
                                    text = rep.text(c.e, leaf)
                                    if text.empty?
                                      rep.missed
                                    else
                                      from_rep = true
                                    end
                                  end
                                  if text.empty?
                                    text = Ends.end_text(c.parent, c.page, end_, c.e, depth, seg_name)
                                  end
                                  list << Members.add_item(list, leaf, text, from_rep)
                                end
                                if (msg = rep.warning) != ""
                                  c.e.emit(Warning.of(c.page.qualified_name, c.macro, msg))
                                end
                                list
                              end)
    end

    module Ends
      # Depths of sysml-iface-ends: AS_WRITTEN without the attribute, the
      # chain as the model writes it (engine.air); ALL for depth=all;
      # otherwise the number of trailing segments of the qualified path.
      AS_WRITTEN = 0
      ALL = -1

      module_function

      # attr is a named attribute of a sysml-iface-ends macro, trimmed.
      def attr(attrs, key)
        (attrs[key] || "").to_s.strip
      end

      # parse_depth reads the depth attribute: empty, a positive number or
      # all.
      def parse_depth(s)
        return AS_WRITTEN if s.empty?
        return ALL if s.casecmp("all").zero?

        d = Integer(s, exception: false)
        if d.nil? || d < 1
          raise Error, "depth #{s.inspect} is not a positive number or all"
        end
        d
      end

      # parse_segment_name reads the name attribute: empty or short, else
      # long. :short uses each element's short name when it has one, else
      # its name; :long always the name.
      def parse_segment_name(s)
        case s.downcase
        when "", "short"
          :short
        when "long"
          :long
        else
          raise Error, "name #{s.inspect} is not short or long"
        end
      end

      # segment_text is the text of one path segment, an element's name
      # (or short name), single quotes stripped, and linked to its page
      # when it has one.
      def segment_text(parent, page, e, seg, id)
        name = e.names.name(id)
        if seg == :short
          short = e.m.short_name(id)
          name = short unless short.empty?
        end
        text = Macros.escape(name.delete("'"))
        href, ok = e.href(page.id, id)
        return Registry.link(parent, id, href, text) if ok

        text
      end

      # end_text is a list item's AsciiDoc: the feature the end connects,
      # each segment linked to its page when it has one. With AS_WRITTEN
      # the feature is the chain as written (engine.air); otherwise it is
      # the feature's qualified path, the owners of the chain's first
      # element followed by the chain, cut to its last depth segments and
      # joined by " :: " (aircraft :: engine :: air). seg names each
      # segment by short name when available (:short) or always by name
      # (:long). An end that connects nothing (an interface def's) shows
      # its name only.
      def end_text(parent, page, end_, e, depth, seg)
        ids = end_.path
        sep = "."
        if depth != AS_WRITTEN && !ids.empty?
          outer = Macros.owners(e, ids[0])
          ids = outer + ids
          ids = ids[-depth..] if depth != ALL && depth < ids.length
          sep = " :: "
        end
        path = ids.map { |id| segment_text(parent, page, e, seg, id) }.join(sep)
        path = Macros.escape(end_.name) if path.empty?
        Macros.passthrough(path)
      end

      # iface_text is a list item's AsciiDoc: the connection by name,
      # linked to its page when it has one, -> , and the partner parts,
      # each linked, joined with ", ". A connection with no partners (a
      # self-loop) shows only the connection and an empty right side.
      def iface_text(parent, page, con, partners, e, seg)
        conn_name = segment_text(parent, page, e, seg, con.id)
        partner_texts = partners.map { |p| segment_text(parent, page, e, seg, p) }
        item = +"#{conn_name} -> "
        item << partner_texts.join(", ") unless partner_texts.empty?
        Macros.passthrough(item)
      end
    end
  end
end
