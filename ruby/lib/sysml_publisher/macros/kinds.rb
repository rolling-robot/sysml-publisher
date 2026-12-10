# Copyright 2026 Petr Mukhachev
# SPDX-License-Identifier: MIT

module SysmlPublisher
  module Macros
    # Kinds finds the element kind a macro names: a metaclass name in any
    # letter case (partUsage, PartUsage). Built on first use, by kinds.
    module Kinds
      # sysml_kinds are the SysML metaclasses an element can be written
      # as, as the SysML v2 API spells an element's @type. Copied from
      # OpenSysML's export tables (internal/translate/export), which are
      # not public API; kinds that occur in the model are accepted too, so
      # a kind missing here still works when the model uses it.
      SYSML_KINDS = %w[
        AcceptActionUsage ActionDefinition ActionUsage
        AllocationDefinition AllocationUsage AnalysisCaseDefinition
        AnalysisCaseUsage AssertConstraintUsage AssignmentActionUsage
        AssociationUsage AttributeDefinition AttributeUsage
        BehaviorUsage BindingConnectorAsUsage BindingConnectorDefinition
        BooleanUsage CalculationDefinition CalculationUsage
        CaseDefinition CaseUsage ClassUsage ConcernDefinition
        ConcernUsage ConjugatedPortDefinition ConnectionDefinition
        ConnectionUsage ConnectorAsUsage ConstraintDefinition
        ConstraintUsage EnumerationDefinition EnumerationUsage
        EventOccurrenceUsage ExhibitStateUsage FlowDefinition FlowUsage
        ForLoopActionUsage IfActionUsage IncludeUseCaseUsage
        IndividualDefinition IndividualUsage InteractionUsage
        InterfaceDefinition InterfaceUsage ItemDefinition ItemUsage
        LibraryPackage MetadataDefinition MetadataUsage
        OccurrenceDefinition OccurrenceUsage Package PartDefinition
        PartUsage PerformActionUsage PortDefinition PortUsage
        PredicateUsage ReferenceUsage RenderingDefinition
        RenderingUsage RequirementDefinition RequirementUsage
        SatisfyRequirementUsage SendActionUsage StateDefinition
        StateUsage StructureUsage SuccessionAsUsage SuccessionFlowUsage
        TerminateActionUsage TransitionUsage UseCaseDefinition
        UseCaseUsage VerificationCaseDefinition VerificationCaseUsage
        ViewDefinition ViewUsage ViewpointDefinition ViewpointUsage
        WhileLoopActionUsage
      ].freeze

      # Index is the kind index: lower-case name → metaclass.
      class Index
        def initialize(m)
          @k = SYSML_KINDS.to_h { |kind| [kind.downcase, kind] }
          m.query(Client.query(select: ["@type"])).each do |e|
            @k[e.type.downcase] = e.type unless e.type.empty?
          end
        end

        # lookup is the metaclass name refers to, and whether it is one.
        def lookup(name)
          [@k[name.downcase], @k.key?(name.downcase)]
        end
      end
    end
  end
end
