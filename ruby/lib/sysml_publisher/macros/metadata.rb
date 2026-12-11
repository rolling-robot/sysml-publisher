# Copyright 2026 Petr Mukhachev
# SPDX-License-Identifier: MIT

module SysmlPublisher
  module Macros
    # MetadataIndex answers questions about metadata, reading the model
    # through props (DS-4): the metadata def a macro names, the
    # element's usages of it, the def's attributes (own, then those of its
    # supertypes, redefinitions folded), and an attribute's value
    # expression.
    module Metadata
      class Index
        NoValue = "(no value)"

        def initialize(m, names)
          @m = m
          @names = names
        end

        # definition finds the metadata def a macro names, the way every
        # macro reads a name (Index#resolve), among metadata defs only:
        # Info, Plant::Info, or a short name.
        def definition(target, n)
          if target.empty?
            raise Error, "no metadata def named; write sysml-metadata-table::<metadata def>[]"
          end
          @names.resolve(target, n, ->(r) { r.metaclass == "MetadataDefinition" })
        rescue Names::UnknownNameError
          raise Error, "the model has no metadata def #{target.inspect}"
        end

        # usages are the metadata usages the element owns that are typed by
        # def_, in declaration order. Both @def and the prefix form #def
        # give one.
        def usages(element_id, def_id)
          @m.members(element_id).select do |r|
            next false unless r.metaclass == "MetadataUsage"

            @m.props(r.id, "metadataDefinition").ref("metadataDefinition").id == def_id
          end
        end

        # attributes are the attributes of id: its own, then those of its
        # supertypes, nearest first. One a nearer feature redefines is not
        # repeated, transitively: a redefinition may itself redefine
        # another attribute.
        #
        # The walk stops at standard-library elements, whose reads make
        # OpenSysML build a whole library document (AGENTS.md §13, 13); a
        # root that is itself a library element is still read, since a
        # macro can name one.
        def attributes(root)
          features = []
          seen = {}
          visited = {}
          queue = [root]
          until queue.empty?
            id = queue.shift
            next if visited[id]

            visited[id] = true
            next if id != root && !@m.contains?(id)

            @m.members(id).each do |f|
              next if !%w[AttributeUsage ReferenceUsage].include?(f.metaclass) || seen[f.id]

              seen[f.id] = true
              features << f
            end
            queue.concat(@m.generals(id))
          end
          # Every feature a collected feature redefines is not repeated.
          # The relation is followed transitively; a library feature's own
          # redefinitions are not read.
          redefined = {}
          mark = lambda do |id|
            @m.redefined(id).each do |r|
              next if redefined[r]

              redefined[r] = true
              mark.call(r) if @m.contains?(r)
            end
          end
          features.each do |f|
            mark.call(f.id) if @m.contains?(f.id)
          end
          features.reject { |f| redefined[f.id] }
        end

        # label is the presentation label of a metadata def attribute: the
        # body of its first representation, trimmed; "" when it has none,
        # in which case the attribute is named by its own name (the
        # metadata-table and catalog columns).
        def label(attr)
          @m.representations(attr).each do |r|
            l = r.body.strip
            return l unless l.empty?
          end
          ""
        end

        # order is the value of a def attribute's nested "order" literal,
        # 0 when it has none: the column order a catalog sorts its columns
        # by.
        def order(attr)
          @m.members(attr).each do |f|
            next unless @names.names(f.id).include?("order")

            expr = value_of(f.id)
            next if expr.empty?

            p = @m.props(expr, "value")
            return Integer(p.str("value")) if p.str("value").match?(/\A-?\d+\z/)
          end
          0
        end

        # value is the expression giving attr's value in usage u: the one u
        # binds, else the one the metadata def gives (a default, or a fixed
        # = value), following the attribute's own redefinitions; "" when
        # there is none.
        def value(u, attr)
          @m.members(u).each do |f|
            @m.redefined(f.id).each do |r|
              next unless r == attr

              v = value_of(f.id)
              return v unless v.empty?
            end
          end
          seen = {}
          a = attr
          until a.empty? || seen[a]
            seen[a] = true
            v = value_of(a)
            return v unless v.empty?

            rs = @m.redefined(a)
            return "" if rs.empty?

            a = rs[0]
          end
          ""
        end

        # value_of is the id of the expression a feature's value is, ""
        # when none. The export gives the value expression as the
        # feature's owned member, an element of an expression metaclass
        # beside the multiplicity member every usage owns and beside any
        # nested feature (a def attribute's `attribute order` child is an
        # owned member too); the `value` property answers nothing. An
        # expression metaclass is a Literal* or an *Expression (the SysML
        # v2 abstract syntax); no *Usage is either.
        def value_of(feature)
          @m.members(feature).each do |mem|
            return mem.id if mem.metaclass.start_with?("Literal") || mem.metaclass.end_with?("Expression")
          end
          ""
        end

        # value_text is how a value is shown: a string without its quotes,
        # anything else as the model writes it (7, true, Level::low,
        # 1 + 2). The model gives no source text for an expression
        # (AGENTS.md §13), so it is written back from the expression's
        # parts: literals, references and operators; any other expression
        # shows as its metaclass.
        def value_text(expr)
          expr_text(expr, true)
        end

        def expr_text(expr, top)
          p = @m.props(expr, "value", "operator", "argument", "referent")
          case p.element.metaclass
          when "LiteralString"
            return p.str("value") if top

            "\"#{p.str("value").gsub('\\', "\\\\\\\\").gsub('"', '\\"')}\""
          when "LiteralInteger", "LiteralRational", "LiteralBoolean"
            p.str("value")
          when "LiteralInfinity"
            "*"
          when "NullExpression"
            "null"
          when "FeatureReferenceExpression"
            reference_text(p.ref("referent"))
          when "OperatorExpression"
            args = p.refs("argument")
            op = p.str("operator")
            parts = args.map { |a| expr_text(a.id, false) }
            case parts.length
            when 1
              if !op.empty? && op[0] >= "a" && op[0] <= "z"
                "#{op} #{parts[0]}" # not x
              else
                "#{op}#{parts[0]}" # -x
              end
            when 2
              if op == "["
                # A quantity literal the model wrote with a unit
                # (12.0 [kg]): magnitude in brackets over the unit's name.
                "#{parts[0]} [#{parts[1]}]"
              elsif top
                "#{parts[0]} #{op} #{parts[1]}"
              else
                "(#{parts[0]} #{op} #{parts[1]})"
              end
            else
              p.element.metaclass
            end
          else
            p.element.metaclass
          end
        end

        # reference_text writes a reference: an enumeration literal with
        # its enumeration's name (Level::low), anything else by its name.
        def reference_text(r)
          name = @names.name(r.id)
          owner = @m.owner(r.id)
          if owner.metaclass == "EnumerationDefinition"
            on = @names.name(owner.id)
            return "#{Metadata.quote_name(on)}::#{Metadata.quote_name(name)}"
          end
          Metadata.quote_name(name)
        end

        # attribute_value is the value of the metadata attribute ref names,
        # as sysml-metadata-table shows it: the value the usage binds, else
        # the metadata def's, written as in the model, else NoValue. An
        # element carrying the metadata more than once gives each usage's
        # value, joined by ", ".
        def attribute_value(ref)
          ref.usages.map do |u|
            expr = value(u.id, ref.attr.id)
            expr.empty? ? NoValue : value_text(expr)
          end.join(", ")
        end
      end

      module_function

      # quote_name writes a name as a qualified name segment: quoted, as
      # SysML writes it, when it is not a basic name ('de-icing fluid').
      def quote_name(name)
        return name if name.match?(/\A[A-Za-z_][A-Za-z0-9_]*\z/)

        "'#{name.gsub("\\") { |c| "\\\\#{c}" }.gsub("'") { |c| "\\\\#{c}" }}'"
      end
    end
  end
end
