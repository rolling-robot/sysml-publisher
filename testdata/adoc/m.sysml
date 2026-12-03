// The adoc library's fixture (PG-7): the Adoc documentation library in
// Adoc.sysml, used here on every kind the keyword takes. The // notes state
// the expectations; the tree test checks the inherited representations.
package Model {
	private import Adoc::*;

	// An annotated definition: its implied subclassification of AdocPart
	// exports nowhere (AGENTS.md §13), so it has no inherited representation
	// and its page is empty.
	#adoc part def PD;

	// Annotated usages: each inherits the skeleton of its kind's adoc
	// definition, through the base type the annotation names.
	#adoc part p;
	#adoc action a;
	#adoc requirement r;

	part sys {
		part p1;
		part p2;
		#adoc interface i connect p1 to p2;

		// A satisfy asserts its requirement: the requirement's skeleton
		// gives it no page (PG-7).
		satisfy r;
	}

	// An unannotated usage typed by an adoc definition: it inherits the
	// skeleton the plain way, through its typing.
	part unannotated : AdocPart;
}
