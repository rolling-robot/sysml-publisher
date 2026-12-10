# Copyright 2026 Petr Mukhachev
# SPDX-License-Identifier: MIT

module SysmlPublisher
  module Macros
    # The requirement relationship macros' machinery (MC-28..MC-32): the
    # req index, the whole-model reverse index of requirements to the
    # satisfies asserting them and the requirements they derive from,
    # built on first use and shared by every page (MC-3).

    # is_requirement is whether elements of metaclass type are
    # requirements. A SatisfyRequirementUsage is one: it is a
    # RequirementUsage that also asserts satisfaction, and it inherits the
    # requirement's representations (PG-7), so the macros show its details
    # too.
    def self.is_requirement(metaclass)
      %w[RequirementUsage RequirementDefinition SatisfyRequirementUsage].include?(metaclass)
    end

    # indefinite is the English article before a metaclass name: "an"
    # before a vowel, "a" otherwise, so the failure message reads well.
    def self.indefinite(name)
      return "a" if name.empty?
      return "an" if "AEIOU".include?(name[0])

      "a"
    end

    # Satisfy is one assertion that a requirement is satisfied: qn is the
    # satisfy usage's qualified (or positional) name, owner the id of the
    # element that owns it, satisfier the id of the feature written in its
    # by ("" when none).
    Satisfy = Data.define(:qn, :owner, :satisfier)

    # ReqIndex is the requirement relationship index: satisfies maps a
    # requirement id to its satisfies; satisfying an element id to the
    # requirement ids it satisfies; upstream a requirement id to what it
    # derives from; downstream a requirement id to what derives from it.
    class ReqIndex
      def initialize
        @satisfies = Hash.new { |h, k| h[k] = [] }
        @satisfying = Hash.new { |h, k| h[k] = [] }
        @upstream = Hash.new { |h, k| h[k] = [] }
        @downstream = Hash.new { |h, k| h[k] = [] }
      end

      attr_reader :satisfies, :satisfying, :upstream, :downstream

      # satisfiers is the ids of the elements satisfying the requirement:
      # each satisfy's satisfying feature, else the element that owns the
      # satisfy (its subject); a satisfy naming neither is skipped, a
      # satisfier named twice once.
      def satisfiers(id)
        out = []
        satisfies[id].each do |s|
          sid = s.satisfier
          sid = s.owner if sid.empty?
          next if sid.empty?
          next if out.include?(sid)

          out << sid
        end
        out
      end

      def satisfied(id)
        satisfying[id]
      end

      # derivation_type? is whether a connection is typed by the
      # Requirements library's Derivation connection definition, under
      # either spelling of the library package (the pinned OpenSysML names
      # RequirementDerivation, the current DerivationConnections).
      def self.derivation_type?(types)
        types.any? do |t|
          %w[DerivationConnections::Derivation RequirementDerivation::Derivation]
            .include?(t.qualified_name)
        end
      end
    end
  end
end
