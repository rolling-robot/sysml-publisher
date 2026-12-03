/*
 * The Adoc documentation library.
 *
 * Write #adoc on a part, action, requirement or interface — a usage or a
 * definition — and the element is annotated with AdocMetadata, whose base
 * type makes it specialize the matching abstract definition here (SysML v2
 * §7.27 user-defined keywords). The abstract definitions each carry an
 * asciidoc representation, the page skeleton, so an annotated element's
 * page shows it without the model writing any representation of its own:
 *
 *     #adoc part def Battery :> Part;
 *     #adoc part powerPack : Battery;
 *
 * The library sits in the model folder, so the tool sends it to the SysML
 * service with the model and its names resolve everywhere (import Adoc::*,
 * or Adoc::adoc for the keyword alone).
 */
library package Adoc {
	doc
	/*
	 * The adoc documentation library: the user-defined keyword #adoc and
	 * the asciidoc page skeletons it brings to parts, actions, requirements
	 * and interfaces.
	 */

	private import Metaobjects::SemanticMetadata;
	private import Parts::*;
	private import Actions::*;
	private import Requirements::*;
	private import Interfaces::*;

	/* The page skeletons. */

	abstract part def AdocPart :> Part {
		doc /* The adoc skeleton of a part's page. */
		rep language "asciidoc"
		/*
		= sysml-name:[] (sysml-short-name:[])

		sysml-doc::[]

		== Members

		sysml-members-list::[]
		*/
	}

	abstract action def AdocAction :> Action {
		doc /* The adoc skeleton of an action's page. */
		rep language "asciidoc"
		/*
		= sysml-name:[] (sysml-short-name:[])

		sysml-doc::[]

		== Steps

		sysml-members-list::[]
		*/
	}

	abstract requirement def AdocRequirement {
		doc /* The adoc skeleton of a requirement's page: the requirement
		     * relationship macros, composed. */
		rep language "asciidoc"
		/*
		= sysml-name:[]

		sysml-doc::[]

		== Derived from
		sysml-derived-from::[]

		== Satisfied by
		sysml-satisfied-by::[]

		== Assumptions
		sysml-assumptions::[]

		== Derived requirements
		sysml-derives::[]
		*/
	}

	abstract interface def AdocInterface :> Interface {
		doc /* The adoc skeleton of an interface's page. */
		rep language "asciidoc"
		/*
		= sysml-name:[]

		sysml-doc::[]

		== Ends

		sysml-iface-ends::[]
		*/
	}

	/* The keyword's base types: one plural feature per kind, as the
	 * Requirements library's plural features are (KerML 8.3.4.9). An
	 * annotated usage subsets the plural, an annotated definition
	 * subclassifies what the plural is typed by. */

	abstract part adocParts : AdocPart[0..*] nonunique :> parts;

	abstract action adocActions : AdocAction[0..*] nonunique :> actions;

	abstract requirement adocRequirements : AdocRequirement[0..*] nonunique;

	abstract interface adocInterfaces : AdocInterface[0..*] nonunique :> interfaces;

	/* The keyword: #adoc on an element annotates it with AdocMetadata. The
	 * base type binding is model-level evaluated per annotation, so each
	 * kind gets its own plural: the interface first, since a connection
	 * usage's metaclass specializes PartUsage's (Interfaces are
	 * Connections, which are Parts). */
	metadata def <adoc> AdocMetadata :> SemanticMetadata {
		:> annotatedElement : SysML::PartDefinition;
		:> annotatedElement : SysML::PartUsage;
		:> annotatedElement : SysML::ActionDefinition;
		:> annotatedElement : SysML::ActionUsage;
		:> annotatedElement : SysML::RequirementDefinition;
		:> annotatedElement : SysML::RequirementUsage;
		:> annotatedElement : SysML::InterfaceDefinition;
		:> annotatedElement : SysML::InterfaceUsage;
		:>> baseType = if annotatedElement istype SysML::InterfaceDefinition ? adocInterfaces meta SysML::Usage
			else if annotatedElement istype SysML::InterfaceUsage ? adocInterfaces meta SysML::Usage
			else if annotatedElement istype SysML::RequirementDefinition ? adocRequirements meta SysML::Usage
			else if annotatedElement istype SysML::RequirementUsage ? adocRequirements meta SysML::Usage
			else if annotatedElement istype SysML::ActionDefinition ? adocActions meta SysML::Usage
			else if annotatedElement istype SysML::ActionUsage ? adocActions meta SysML::Usage
			else if annotatedElement istype SysML::PartDefinition ? adocParts meta SysML::Usage
			else adocParts meta SysML::Usage;
	}
}
