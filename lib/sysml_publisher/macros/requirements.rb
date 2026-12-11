# Copyright 2026 Petr Mukhachev
# SPDX-License-Identifier: MIT

module SysmlPublisher
  module Macros
    # The requirement relationship macros (MC-28..MC-32): small block
    # macros, one per relationship a requirement takes part in, for the
    # user to compose on the requirement's page — sysml-derived-from,
    # sysml-derives, sysml-satisfied-by and sysml-assumptions — and the
    # reverse of satisfied-by, sysml-satisfies, on the satisfier's page.
    # They share the machinery of req_index.rb and req_env.rb: the req
    # index, the whole-model reverse index of requirements to the
    # satisfies asserting them and the requirements they derive from
    # (MC-3). Each macro's target must be a requirement; a list with
    # nothing to show drops the macro line (MC-12); a target that names no
    # element, or that is not a requirement, fails the macro (MC-19).

    # DerivedFrom is the block macro sysml-derived-from::[<element>][],
    # replaced by a bullet list of the requirements the element derives
    # from: the source ends of the derivation connections whose target end
    # is the element (MC-28), each linked to its page (MC-18).
    DerivedFrom = "sysml-derived-from"
    DerivedFromRole = "sysml-derived-from"

    # Derives is the block macro sysml-derives::[<element>][], replaced by
    # a bullet list of the requirements derived from the element: the
    # target ends of the derivation connections whose source end is the
    # element (MC-29), each linked (MC-18).
    Derives = "sysml-derives"
    DerivesRole = "sysml-derives"

    # SatisfiedBy is the block macro sysml-satisfied-by::[<element>][],
    # replaced by a bullet list of what satisfies the element: for every
    # satisfy usage asserting it, the feature written in its by, else the
    # element that owns the satisfy (`satisfy req;` in a part asserts its
    # subject) (MC-30), each linked (MC-18).
    SatisfiedBy = "sysml-satisfied-by"
    SatisfiedByRole = "sysml-satisfied-by"

    # Assumptions is the block macro sysml-assumptions::[<element>][],
    # replaced by a bullet list of the element's assumption constraints,
    # each as its name, a colon and its documentation as escaped plain
    # text, the name alone when it has no readable documentation (MC-31).
    Assumptions = "sysml-assumptions"
    AssumptionsRole = "sysml-assumptions"

    def self.register_derived_from(reg)
      Requirements.register_req_list(reg, DerivedFrom, DerivedFromRole) { |idx, id| idx.upstream[id] }
    end

    def self.register_derives(reg)
      Requirements.register_req_list(reg, Derives, DerivesRole) { |idx, id| idx.downstream[id] }
    end

    def self.register_satisfied_by(reg)
      Requirements.register_req_list(reg, SatisfiedBy, SatisfiedByRole) { |idx, id| idx.satisfiers(id) }
    end

    def self.register_assumptions(reg)
      Registry.register_block(reg.ad_registry, reg.env, Assumptions, ["rep"], Members.method(:rep_written),
                              lambda do |c|
                                id = Requirements.req_target(c)
                                assumed = c.model.props(id, "assumedConstraint")
                                rep = Members::RepItems.new(c.attrs)
                                items = []
                                assumed.refs("assumedConstraint").each do |a|
                                  def_ = c.e.assumption_text(a.id)
                                  text = ""
                                  from_rep = false
                                  if rep.enabled?
                                    text = rep.text(c.e, a.id)
                                    if text.empty?
                                      rep.missed
                                    else
                                      from_rep = true
                                    end
                                  end
                                  if text.empty?
                                    next if def_.empty? # nothing at all: not listed, and not missed

                                    text = Macros.passthrough(def_)
                                  end
                                  items << [a.id, text, from_rep]
                                end
                                next nil if items.empty? # nothing to list; the macro line is dropped

                                list = Asciidoctor::List.new(c.parent, :ulist)
                                list.update_attributes("role" => AssumptionsRole)
                                items.each do |(iid, text, from_rep)|
                                  list << Members.add_item(list, iid, text, from_rep)
                                end
                                if (msg = rep.warning) != ""
                                  c.e.emit(Warning.of(c.page.qualified_name, c.macro, msg))
                                end
                                list
                              end)
    end

    module Requirements
      module_function

      # req_target is the requirement the macro's target names: the
      # element whose context the macro runs in without a target (MC-2),
      # else the element the target names (MC-15). A target that is not a
      # requirement fails the macro (MC-19).
      def req_target(c)
        id = c.element.id
        unless c.target.empty?
          id = Names.name_target(c.target, c.element, c.e)
        end
        metaclass = c.model.props(id).element.metaclass
        unless Macros.is_requirement(metaclass)
          raise Error, "#{c.e.names.qualified_name_or(id)} is #{Macros.indefinite(metaclass)} #{metaclass}, not a requirement; name a requirement"
        end
        id
      end

      # register_req_list registers one of the list macros over the req
      # index: the target is resolved as req_target, and the list holds
      # one item per id pick answers, linked (MC-18) or, with the rep
      # attribute, showing the item's representation (MC-33); no id, the
      # macro line is dropped (MC-12).
      def register_req_list(reg, name, role, &pick)
        Registry.register_block(reg.ad_registry, reg.env, name, ["rep"], Members.method(:rep_written),
                                lambda do |c|
                                  id = req_target(c)
                                  idx = c.e.reqs
                                  rep = Members::RepItems.new(c.attrs)
                                  list = req_list(c, role, pick.call(idx, id), rep)
                                  if (msg = rep.warning) != ""
                                    c.e.emit(Warning.of(c.page.qualified_name, c.macro, msg))
                                  end
                                  list
                                end)
      end

      # req_list builds the ulist: one item per id, linked to the
      # element's page when it has one and is not the page the macro is on
      # (MC-18). No id, no list: the macro line is dropped (MC-12).
      def req_list(c, role, ids, rep)
        return nil if ids.empty?

        list = Asciidoctor::List.new(c.parent, :ulist)
        list.update_attributes("role" => role)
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
            name = c.e.names.name(id)
            text = c.e.link_to(c.parent, c.page.id, id, Macros.escape(name))
            text = Macros.passthrough(text)
          end
          list << Members.add_item(list, id, text, from_rep)
        end
        list
      end
    end
  end
end
