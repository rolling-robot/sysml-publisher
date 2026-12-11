# Copyright 2026 Petr Mukhachev
# SPDX-License-Identifier: MIT

module SysmlPublisher
  module Macros
    # MemberList is the block macro sysml-member-list::[<element>][],
    # replaced by a bullet list of the owned members of the element the
    # target names (MC-12), the page's element without one. The filter
    # attribute names a SysML v2 element-filter expression, read as expose
    # reads one (`expose X::*[<expression>]`), which keeps only the
    # members it admits.
    MemberList = "sysml-member-list"

    # MemberListRole is the role of the list, for styling.
    MemberListRole = "sysml-member-list"

    def self.register_member_list(reg)
      Registry.register_block(reg.ad_registry, reg.env, MemberList, %w[rep filter], Members.method(:members_written),
                              lambda do |c|
                                n = c.element
                                id = n.id
                                unless c.target.empty?
                                  id = Members.members_element(c.target, n, c.e)
                                end
                                all = Members.members(c.model, c.e, id)
                                members = all
                                with_types = true
                                judge = nil
                                if (expr = Members.member_filter(c.attrs)) != ""
                                  judge = Members::FilterJudge.new(c.e, expr, "list item", "list items")
                                  members = all.select { |mem| judge.admits(mem.id) }
                                  with_types = false
                                end
                                next nil if members.empty? # nothing to list; the macro line is dropped

                                rep = Members::RepItems.new(c.attrs)
                                list = Asciidoctor::List.new(c.parent, :ulist)
                                list.update_attributes("role" => MemberListRole)
                                members.each do |mem|
                                  text = ""
                                  from_rep = false
                                  if rep.enabled?
                                    text = rep.text(c.e, mem.id)
                                    if text.empty?
                                      rep.missed
                                    else
                                      from_rep = true
                                    end
                                  end
                                  if text.empty?
                                    text = Members.member_text(c.parent, c.page, mem, c.e, with_types)
                                  end
                                  list << Members.add_item(list, mem.id, text, from_rep)
                                end
                                if (msg = rep.warning) != ""
                                  c.e.emit(Warning.of(c.page.qualified_name, c.macro, msg))
                                end
                                if (msg = judge&.warning) && msg != ""
                                  c.e.emit(Warning.of(n.qualified_name, c.macro, msg))
                                end
                                list
                              end)
    end

    module Members
      # member is an owned member as sysml-member-list shows it.
      Member = Data.define(:id, :name, :metaclass, :types)

      # not_members are the metaclasses of owned members that
      # sysml-member-list leaves out (MC-12): annotations, which annotate
      # the owner rather than make it up, and multiplicities, which are
      # part of the owner's declaration (OpenSysML gives every usage one,
      # its implicit [1..1] included).
      NOT_MEMBERS = %w[
        Comment Documentation TextualRepresentation MetadataUsage
        MetadataFeature Multiplicity MultiplicityRange
      ].to_h { |k| [k, true] }.freeze

      # members are the owned members of element id, in declaration order,
      # other than annotations and multiplicities.
      def self.members(m, e, id)
        m.members(id).filter_map do |r|
          next nil if NOT_MEMBERS[r.metaclass]

          name = e.names.name(r.id)
          types = m.types(r.id)
          type_names = types.filter_map do |typ|
            # from the qualified name: library types need no read
            tn = typ.name
            tn = m.name(typ.id) if tn.empty?
            tn.empty? ? nil : tn
          end
          Member.new(id: r.id, name:, metaclass: r.metaclass, types: type_names)
        end
      end

      # members_element is the element whose members sysml-member-list
      # shows: the target names an element (MC-15). A kind name is no
      # target: kinds are selected with a filter expression.
      def self.members_element(target, n, e)
        target_element(target, n, e) { |kind| "to select the members of a kind, write filter=\"@SysML::#{kind}\"" }
      end

      # target_element is the element a macro's target names (MC-15); a
      # kind name is no target, and kind_hint says what the reader can
      # write instead.
      def self.target_element(target, n, e, &kind_hint)
        begin
          r = e.names.resolve(target, n, nil)
          return r.id
        rescue Names::UnknownNameError
          kind, ok = e.kinds.lookup(target)
          if ok
            raise Error, "the model has no element named #{target.inspect}; #{target} is an element kind; #{kind_hint.call(kind)}"
          end
          raise
        end
      end

      # member_filter is the macro call's filter attribute, trimmed; ""
      # when the macro has none.
      def self.member_filter(attrs)
        (attrs["filter"] || "").to_s.strip
      end

      # filter_judge... FilterJudge is a filter expression judged per
      # member, the way expose admits the filter of an import (`expose
      # X::*[<expression>]`, MC-12): the service evaluates the expression
      # with the member as the classified element, through the same code a
      # filter condition runs, so `@T` answers the conformance `@T` states
      # and `(as T).f` reads what an annotation of T binds f to. A member
      # the expression rejects is dropped; one it cannot judge is kept,
      # and the macro warns once — an unevaluable filter never silently
      # hides model content.
      class FilterJudge
        def initialize(env, expr, one, many)
          @env = env
          @expr = expr
          @one = one
          @many = many
          @kept = 0    # elements the expression admitted
          @dropped = 0 # elements the expression rejected
          @unsure = 0  # elements kept because the expression could not be judged
          @why = nil
        end

        # admits is whether the element stays in the output; it never
        # fails: an expression that cannot be judged keeps the element for
        # the warning to report.
        def admits(id)
          keep, unsure, err = @env.filter_verdict(id, @expr)
          if unsure
            @unsure += 1
            @why ||= err
          elsif keep
            @kept += 1
          else
            @dropped += 1
          end
          keep
        end

        # warning is what the macro warns when the expression could not
        # judge every member it was asked of (MC-19, MC-7), nothing when it
        # judged them all or none was judged at all.
        def warning
          return "" if @unsure.zero?
          return "the filter could not judge any #{@one}: #{@why}" if @kept.zero? && @dropped.zero?

          format("the filter could not judge %d of %d %s: %s",
                 @unsure, @kept + @dropped + @unsure, @many, @why)
        end
      end

      # member_text is a list item's AsciiDoc: the member's name, linked
      # to its page when it has one, and its types in parentheses when
      # with_types is set and it has any: mass (Real).
      def self.member_text(parent, page, member, e, with_types)
        text = e.link_to(parent, page.id, member.id, Macros.escape(member.name))
        if with_types && !member.types.empty?
          text += " (#{Macros.escape(member.types.join(', '))})"
        end
        Macros.passthrough(text)
      end

      # rep_empty_text is the principal text of a list item whose
      # representation body has no AsciiDoc header (MC-33): the built-in
      # {empty} attribute resolves to nothing, so the item carries the
      # attached blocks and no line of its own.
      RepEmptyText = "{empty}"

      # add_item is a list item of a list macro: the text, and, when it
      # came from the element's representation (MC-33), the element's id
      # as the sysml-element attribute, so the macros in the body describe
      # the element the item is of — the usage, when the representation is
      # inherited — not the page's. A fallback item, the default text,
      # carries none. The body's first non-blank line as an AsciiDoc
      # header (rep_header) gives the item the header's title as its text
      # and parses the content after it as the item's attached blocks; a
      # body without a header gives the item the {empty} text and parses
      # the whole body as its attached blocks, the macros in them
      # describing the item's element like a title's.
      def self.add_item(list, id, text, from_rep)
        rest = nil
        if from_rep
          body = text
          title, content, ok = rep_header(body)
          if ok
            text, rest = title, content
          else
            text, rest = RepEmptyText, body
          end
        end
        item = Asciidoctor::ListItem.new(list, text)
        if from_rep
          item.set_attr(AttrElement, id, true)
          unless rest.empty?
            begin
              Macros.parse_content(item, rest)
            rescue StandardError => e
              raise Error, "parsing the representation body after the header: #{e.message}"
            end
          end
        end
        item
      end

      # rep_header splits a representation body at its AsciiDoc header
      # (MC-33): a body whose first non-blank line is the doctitle form —
      # one =, then whitespace and text, Asciidoctor's level-0 atx title,
      # the same line the page rendering reads for the page title (PG-10;
      # Asciidoctor skips the blank lines before it) — gives the title and
      # the content after that line, ok true: a list item whose line is
      # the title and whose attached blocks are the content. A body
      # without one gives ok false and no answer.
      def self.rep_header(body)
        lines = body.split("\n", -1)
        i = 0
        i += 1 while i < lines.length && lines[i].strip.empty?
        return ["", "", false] if i == lines.length

        line = lines[i]
        # The doctitle form is a single = followed by whitespace and text
        # (Asciidoctor's AtxSectionTitleRx at level 0): =T and ==T are not
        # it.
        return ["", "", false] if line.length < 2 || line[0] != "=" || (line[1] != " " && line[1] != "\t")

        title = line[1..].strip
        return ["", "", false] if title.empty?

        # A trailing marker of the opening's length closes the title, as
        # the atx rule has it: "= T =" titles T, "= T= " does not.
        s = title.rstrip
        if s.length > 1 && s.end_with?("=")
          before = s[0..-2].rstrip
          title = before if !before.empty? && s.length - before.length > 1
        end
        [title, lines[(i + 1)..].join("\n"), true]
      end

      # rep_written is the written form of a list macro whose only
      # attribute is rep: the macro as written, the language when given,
      # [] otherwise.
      def self.rep_written(name, sep, target, attrs)
        language = attr_language(attrs, "rep")
        attrs_text = language.empty? ? "[]" : "[#{language}]"
        "#{name}#{sep}#{target}#{attrs_text}"
      end

      # rep_attr is the rep attribute of a list macro (MC-33), unescaped
      # and trimmed; "" when the macro has none. attr_language is an
      # attribute naming a representation language, unescaped and
      # trimmed.
      def self.attr_language(attrs, key)
        (attrs[key] || "").to_s
          .then { |l| l.gsub("&lt;", "<").gsub("&gt;", ">").gsub("&amp;", "&") }
          .strip
      end

      # repItems is the rep attribute of a list macro (MC-33): the
      # language whose representation each list item is built from. The
      # body is read as AsciiDoc blocks, like sysml-rep:: inserts a body
      # (MC-27): its first non-blank line as a header gives the item's
      # text (add_item), a body without one the {empty} text, and the rest
      # the item's attached blocks. An item whose element has no
      # representation in the language, own or inherited, falls back to
      # the item's default text, and the macro warns once.
      class RepItems
        def initialize(attrs)
          @language = Members.attr_language(attrs, "rep")
          @found = 0   # items whose text came from a representation
          @missing = 0 # items that fell back to their default text
        end

        # enabled? is whether the macro has a rep attribute naming a
        # language.
        def enabled?
          !@language.empty?
        end

        # text is the list item's text from the element's representations
        # in the language: the bodies joined, raw, for add_item to split at
        # a header and parse as the item's blocks — the reading
        # sysml-rep:: gives a body (MC-27). The answer is "" when the
        # element has none: the caller falls back to the item's default
        # text and says so with missed.
        def text(e, id)
          bodies = Members.element_reps(e.m, id, @language)
          return "" if bodies.empty?

          @found += 1
          bodies.join("\n")
        end

        # missed says the item fell back to its default text, for the
        # warning.
        def missed
          @missing += 1
        end

        # warning is what the macro warns when items fell back (MC-19,
        # MC-7), nothing when every item asked came from a representation
        # or none did.
        def warning
          return "" if @missing.zero?
          return "no list item has a representation in language #{@language.inspect}" if @found.zero?

          format("%d of %d list items have no representation in language %s",
                 @missing, @found + @missing, @language.inspect)
        end
      end

      # members_written is the written form of sysml-member-list: the
      # macro as written, the rep attribute named-style like the other
      # macros with more attributes than one, and the filter expression
      # with it.
      def self.members_written(name, sep, target, attrs)
        attrs_text = ""
        language = attr_language(attrs, "rep")
        if language != ""
          attrs_text = "[rep=#{language}"
          if (f = member_filter(attrs)) != ""
            attrs_text += ", filter=#{f}"
          end
          attrs_text += "]"
        elsif (f = member_filter(attrs)) != ""
          attrs_text = "[filter=#{f}]"
        end
        attrs_text = "[]" if attrs_text.empty?
        "#{name}#{sep}#{target}#{attrs_text}"
      end

      # element_reps are the bodies of the element's representations in
      # the language: its own, in declaration order; none, the nearest
      # inherited ones — its specializations breadth first, nearest first,
      # each once, the first reached element with one in the language
      # giving its bodies (PG-7's walk, as the list macros' rep attribute
      # reads them, MC-33). OpenSysML rejects specialization cycles; the
      # visited set keeps the walk safe regardless.
      def self.element_reps(m, id, language)
        bodies = own_reps(m, id, language)
        return bodies unless bodies.empty?

        seen = { id => true }
        frontier = [id]
        until frontier.empty?
          next_frontier = []
          frontier.each do |fid|
            m.generals(fid).each do |gen|
              next if seen[gen]

              seen[gen] = true
              bodies = own_reps(m, gen, language)
              return bodies unless bodies.empty?

              next_frontier << gen
            end
          end
          frontier = next_frontier
        end
        []
      end

      # own_reps are the bodies of the element's own representations in
      # the language, in declaration order, each trimmed.
      def self.own_reps(m, id, language)
        m.representations(id)
         .select { |r| r.language.casecmp(language).zero? }
         .map { |r| r.body.strip }
      end
    end
  end
end
