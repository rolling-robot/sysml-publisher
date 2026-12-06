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
	private import ScalarValues::*;

	/* The page skeletons. */

	/* Every #adoc part, and every part that specializes one, shows this
	 * icon before its page in the sidebar (SB-7, SB-8): Material Symbols has
	 * a brick, with more detail than Material Icons' view_in_ar. */
	abstract part def AdocPart :> Part {
		@Publisher {
            icon = "brick";
            iconFontFamily = "Material Symbols Outlined"; }
		doc /* The adoc skeleton of a part's page: its documentation, its
		     * attributes and values, its members and its interfaces. */
		rep language "asciidoc"
		/*
		= sysml-name:[]

		sysml-doc::[]

		== Properties

		sysml-value-table::[]

		== Members

		sysml-member-list::[filter="@SysML::PartUsage"]

		== Interfaces

		sysml-ifaces::[]
		*/
	}

	/* Every #adoc action shows this icon before its page in the sidebar
	 * (SB-7). */
	abstract action def AdocAction :> Action {
		@Publisher { icon = "label_important"; }
		doc /* The adoc skeleton of an action's page. */
		rep language "asciidoc"
		/*
		= sysml-name:[]

		sysml-doc::[]

		== Steps

		sysml-member-list::[]
		*/
	}

	/* Every #adoc requirement shows this icon before its page in the
	 * sidebar (SB-7). */
	abstract requirement def AdocRequirement {
		@Publisher { icon = "checklist"; }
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

	/* Every #adoc interface shows this icon before its page in the
	 * sidebar (SB-7). */
	abstract interface def AdocInterface :> Interface {
		@Publisher { icon = "settings_ethernet"; }
		doc /* The adoc skeleton of an interface's page. */
		rep language "asciidoc"
		/*
		= sysml-name:[]

		sysml-doc::[]

		== Ends

		sysml-iface-ends::[]

        == Figure

        sysml-fig::[]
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

	/* A page's sidebar icon (SB-7, SB-8). @Publisher on any element puts an
	 * icon before its page in the sidebar:
	 *
	 *     @Publisher { icon = "settings"; iconColor = "#0f62fe"; }
	 *
	 * icon is the icon font's ligature name; iconColor a CSS colour, the
	 * sidebar's by default; iconFontFamily the font to show the name in:
	 * Material Icons by default, "Material Symbols Outlined" for that set's
	 * own names (brick, for one), or another font's family, unchecked. An
	 * element with no @Publisher shows the icon of the nearest element it
	 * specializes; the nearest annotation that binds an icon wins. A name
	 * the set does not have, or a colour that is no CSS colour, warns and
	 * shows the fallback glyph. */
	metadata def Publisher {
		attribute icon : String;
		attribute iconColor : String;
		attribute iconFontFamily : String;
	}
}
