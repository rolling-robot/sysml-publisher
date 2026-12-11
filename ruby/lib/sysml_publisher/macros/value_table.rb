# Copyright 2026 Petr Mukhachev
# SPDX-License-Identifier: MIT

module SysmlPublisher
  module Macros
    # ValueTable is the block macro sysml-value-table::[<element>][],
    # replaced by a table of the attributes of the element the target
    # names (MC-34): its own attributes first, then those it inherits
    # through its general types, one row each, the value evaluated with
    # the element as subject and shown as sysml-value shows it (MC-14).
    # The filter attribute is an element-filter expression judged per row,
    # as sysml-member-list's is (MC-12).
    ValueTable = "sysml-value-table"

    # ValueTableRole is the role of the table, for styling.
    ValueTableRole = "sysml-value-table"

    def self.register_value_table(reg)
      Registry.register_block(reg.ad_registry, reg.env, ValueTable, %w[filter], method(:value_table_written),
                              lambda do |c|
                                n = c.element
                                unless c.target.empty?
                                  id = Members.target_element(c.target, n, c.e) { |_k| "a value table lists an element's attributes, not a kind" }
                                  n = Element.new(id:, qualified_name: c.e.names.qualified_name(id))
                                end
                                attrs = c.e.md.attributes(n.id)
                                judge = nil
                                if (expr = Members.member_filter(c.attrs)) != ""
                                  judge = Members::FilterJudge.new(c.e, expr, "table row", "table rows")
                                  attrs = attrs.select { |a| judge.admits(a.id) }
                                end
                                next nil if attrs.empty? # nothing to show; the macro line is dropped

                                tbl, reasons = c.e.value_table(c.parent, c.page.id, n, attrs)
                                if (msg = judge&.warning) && msg != ""
                                  reasons << msg
                                end
                                unless reasons.empty?
                                  c.e.emit(Warning.of(c.page.qualified_name, c.macro, reasons.join("; ")))
                                end
                                tbl
                              end)
    end

    def self.value_table_written(name, sep, target, attrs)
      f = (attrs["filter"] || "").to_s.strip
      attrs_text = f.empty? ? "[]" : "[filter=#{f}]"
      "#{name}#{sep}#{target}#{attrs_text}"
    end

    class Env
      # value_table is the table of attrs, the attributes of subject: each
      # row is the attribute's name, linked from the page of element from
      # (MC-18) when it has one, and its value. reasons are what the table
      # could not show as the value itself: a composite value, or a value
      # that could not be evaluated.
      def value_table(parent, from, subject, attrs)
        tbl, row, finish = Macros.open_table(parent)
        row.call(:head, "Attribute", "Value")
        reasons = []
        attrs.each do |a|
          name = names.name(a.id)
          text, no_value, warning = ["", true, ""]
          if name == Model::UnnamedName
            # An unnamed attribute cannot be evaluated by name; its value
            # is absent, shown as (no value) (MC-34).
            text = Values::NoValue
          else
            # The subject by element id, which the service reads when it is
            # no qualified name (§13, 6) — no name to construct or resolve.
            begin
              v = m.evaluate(subject.id, Metadata.quote_name(name))
              text, no_value, warning = Values.value_cell(name, v)
            rescue Error => e
              text, no_value, warning = Values.value_cell(name, nil, e)
            end
          end
          reasons << warning unless warning.empty?
          cell = Macros.escape(text)
          cell = "<span class=\"no-value\">#{cell}</span>" if no_value
          label = Macros.escape(name)
          if name != Model::UnnamedName
            label = link_to(parent, from, a.id, label)
          end
          row.call(:body, Macros.passthrough(label), Macros.passthrough(cell))
        end
        tbl.update_attributes("role" => ValueTableRole)
        finish.call
        [tbl, reasons]
      end
    end

    # Values formats evaluated values (MC-14).
    module Values
      # value kinds.
      VALUE_PLAIN = 0
      VALUE_NONE = 1     # unset or undetermined
      VALUE_COMPOSITE = 2 # an object made of attributes of its own

      # NoValue is shown for an attribute that has no value.
      NoValue = "(no value)"

      # CompositeText is shown for an attribute whose value is composite:
      # one made of attributes of its own, which has no single value to
      # show.
      CompositeText = "[composite]"

      # value_cell is how a table row shows an evaluated value: its text,
      # or NoValue when it has none or cannot be evaluated, or
      # CompositeText when it is composite. no_value says the cell is the
      # no-value marker (it is styled as one); warning says why the cell
      # is not the value itself, "" when it is.
      def self.value_cell(name, v, err = nil)
        if err
          return [NoValue, true, "#{name} could not be evaluated; shown as #{NoValue}: #{err.message}"]
        end
        text, kind = format_value(v)
        case kind
        when VALUE_COMPOSITE
          [CompositeText, false, "#{name} is composite; shown as #{CompositeText}"]
        when VALUE_NONE
          [NoValue, true, ""]
        else
          [text, false, ""]
        end
      end

      # format_value is how an evaluated value is shown: a quantity as
      # magnitude and unit (5 kg), a string without quotes, an
      # enumeration literal as written (Level::low).
      def self.format_value(v)
        case v
        when nil, Client::SysValue::Unset, Client::SysValue::Undetermined, Client::SysValue::Null
          ["", VALUE_NONE]
        when Client::SysValue::InstanceID
          ["", VALUE_COMPOSITE]
        when Client::SysValue::Quantity
          unit = format_unit(v.unit)
          [unit.empty? ? format_number(v.magnitude) : "#{format_number(v.magnitude)} #{unit}", VALUE_PLAIN]
        when Client::SysValue::MeasurementRef
          [format_unit(v.unit), VALUE_PLAIN]
        when Client::SysValue::EnumLiteral
          [v.name, VALUE_PLAIN]
        when Client::SysValue::Rational
          [format_number(v), VALUE_PLAIN]
        when Integer, Float
          [format_number(v), VALUE_PLAIN]
        when true, false
          [v.to_s, VALUE_PLAIN]
        when String
          [v, VALUE_PLAIN]
        when Array
          parts = v.map do |item|
            s, kind = format_value(item)
            return ["", VALUE_COMPOSITE] if kind == VALUE_COMPOSITE

            kind == VALUE_NONE ? NoValue : s
          end
          return ["", VALUE_NONE] if parts.empty?

          [parts.join(", "), VALUE_PLAIN]
        when Client::SysValue::Infinity
          ["*", VALUE_PLAIN]
        else
          [v.to_s, VALUE_PLAIN]
        end
      end

      # format_number writes a magnitude as a reader expects: integers as
      # they are, a rational as a decimal (10 [km/h] * 2 is 50/9 m/s,
      # shown 5.555…).
      def self.format_number(n)
        case n
        when Integer then n.to_s
        when Float then format("%g", n)
        when Client::SysValue::Rational
          if n.denominator == 1
            n.numerator.to_s
          else
            format("%g", Rational(n.numerator, n.denominator).to_f)
          end
        else
          n.to_s
        end
      end

      # format_unit writes a unit as its symbol. The Service names a unit
      # it composed by its qualified, quoted name (SI::'m³⋅s⁻¹'); a reader
      # wants m³⋅s⁻¹.
      def self.format_unit(unit)
        unit = unit.gsub(/(?:[A-Za-z_][A-Za-z0-9_]*::)+/, "")
        unit.delete_prefix("'").delete_suffix("'").gsub("'", "")
      end
    end
  end
end
