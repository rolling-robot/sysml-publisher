# Copyright 2026 Petr Mukhachev
# SPDX-License-Identifier: MIT

module SysmlPublisher
  module Macros
    # Value is the inline macro sysml-value:<feature>[], replaced by the
    # value of that feature, units included (MC-14). The target names a
    # feature, not an expression: a feature of the element whose context
    # the macro runs in (mass, motor.power), a qualified name
    # (Values::custom::count) or a name relative to it (custom::count). It
    # is evaluated with that element as its subject. A target
    # [<element>::]@<metadata>::<attribute> gives the value of an
    # attribute of metadata applied to an element (@Info::owner), read as
    # sysml-metadata-table reads it (MC-14, MC-13).
    Value = "sysml-value"

    # feature_ref_rx is what a sysml-value target may be: names, plain or
    # quoted, joined by :: or by the feature chain dot. Anything else
    # (operators, literals, calls) is an expression and is refused.
    FEATURE_REF_RX = /\A(?:[A-Za-z_][A-Za-z0-9_]*|'(?:[^'\\]|\\.)*')(?:(?:::|\.)(?:[A-Za-z_][A-Za-z0-9_]*|'(?:[^'\\]|\\.)*'))*\z/

    def self.register_value(reg)
      Registry.register_inline(reg.ad_registry, reg.env, Value, value_macro_rx(Value), [], nil,
                               lambda do |c|
                                 text, kind = Values.value_of_target(c, c.e)
                                 case kind
                                 when Values::VALUE_COMPOSITE
                                   c.warn("#{c.target} is composite; shown as #{Values::CompositeText}")
                                   text = Values::CompositeText
                                 when Values::VALUE_NONE
                                   text = Values::NoValue
                                 end
                                 escape(text)
                               end)
    end

    module Values
      # value_of_target is the value of a sysml-value target as text and
      # its kind: a metadata attribute (the value the element binds, else
      # the def's, NoValue when there is none), a feature of the element
      # whose context the macro runs in or a qualified name, evaluated
      # with that element as subject. An invalid target is an error.
      def self.value_of_target(c, e)
        n, target = c.element, c.target
        if target.empty?
          raise Error, "no feature named; write #{Value}:<feature>[]"
        end
        ref = Metadata.parse_metadata_ref(target, n, e)
        if ref
          if ref.attr.id.empty?
            raise Error, "no attribute named; write #{Value}:[<element>::]@<metadata>::<attribute>[]"
          end
          [e.md.attribute_value(ref), VALUE_PLAIN]
        else
          unless FEATURE_REF_RX.match?(target)
            raise Error, "#{target.inspect} is not a feature name; write a name, a qualified name (A::b) or a feature chain (a.b), not an expression"
          end
          # The element whose context the macro runs in is the subject, so
          # the feature reads its value: its own, a redefinition's, or one
          # from its types.
          v = e.m.evaluate(n.qualified_name, target)
          format_value(v)
        end
      end
    end
  end
end
