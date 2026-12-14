// The requirement macros' fixture (MC-28..MC-32): sysml-derived-from,
// sysml-derives, sysml-satisfied-by, sysml-satisfies and
// sysml-assumptions, composed by the user in the requirement's own asciidoc
// representation. The // notes state what each conversion shows; the tests
// in macros/*_test.go check them.
package Model {
	// a satisfy's part, with a page to link to
	part a {
		rep language "adoc" /*= Part a
		*/
	}

	// The requirement the lists are shown of: a named and an unnamed
	// assumption (each shown as its docs read: the unnamed one's docs
	// alone, the named one as `name: doc`; the export carries
	// assume-constraint docs since the 2026-12-15 nightly), a required
	// constraint (not an assumption), a satisfy naming its satisfier,
	// one asserting its owner, and a requirement derived from it.
	requirement <'R-1'> req {
		rep language "adoc" /*= The requirement req

sysml-doc::[]

*Derived from*
sysml-derived-from::[]

*Derived requirements*
sysml-derives::[]

*Satisfied by*
sysml-satisfied-by::[]

*Assumptions*
sysml-assumptions::[]

sysml-satisfied-by::a[]
sysml-satisfied-by::probe[]

sysml-derives::Nothing[]
*/
		doc /*The system shall do X.*/
		assume constraint {
			doc /*constraint text*/
		}
		assume constraint c2 {
			doc /*other constraint text*/
		}
		require constraint r1 {
			doc /*required constraint text*/
		}
	}

	// Derived from req and deriving req2: its derived-from lists req, its
	// derives lists req2.
	requirement <'R-2'> 'derived' {
		rep language "adoc" /*= The derived requirement

sysml-derived-from::[]
sysml-derives::[]
sysml-satisfied-by::[]
sysml-assumptions::[]
*/
		doc /*The derived shall do Y.*/
	}

	requirement <'R-3'> req2 {
		rep language "adoc" /*= Req2

sysml-derived-from::[]

sysml-derives::'derived'[]

sysml-assumptions::[]

sysml-satisfied-by::a[]

sysml-derived-from::a[]

sysml-derives::Nothing[]
*/
		doc /*Req2 shall do Z.*/
	}

	// An unnamed requirement.
	requirement {
		rep language "adoc" /*sysml-satisfied-by::[]*/
		doc /*An unnamed shall not.*/
	}

	// A requirement with no name, no text and no relationships.
	requirement {
		rep language "adoc" /*sysml-assumptions::[]*/
	}

	// A name with markup characters, escaped in the lists; its assumption
	// shows the escaping.
	requirement <'Q-1'> 'x<y' {
		doc /*Escaped shall be.*/
		assume constraint aq {
			doc /*escaped assumption.*/
		}
	}

	// Derivation, in either notation: the source end is the requirement
	// derived from, the target end the derived one.
	connection der1 : DerivationConnections::Derivation
		connect req to 'derived';
	#RequirementDerivation::derivation connection der2
		connect 'derived' to req2;
	connection der3 : DerivationConnections::Derivation
		connect 'x<y' to req2;

	// Satisfies: one naming its satisfier, one asserting its owner (a
	// satisfy with no by answers the Base library's `that` feature as
	// its satisfying feature, no element of the model, so the owner
	// stands in; §13, 22).
	// sysml-satisfies on a's page lists req with its documentation after
	// the name (linked); doc=false, or the positional false, leaves the
	// name alone; by probe, on any page, lists req as text when the page
	// is req's own (MC-18); req2 satisfies nothing, so its macro line is
	// dropped (MC-12); a doc value that is neither true nor false fails.
	satisfy req by a;
	part probe {
		satisfy req;
	}
}
