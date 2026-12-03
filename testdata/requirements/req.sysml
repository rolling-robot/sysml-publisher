// The sysml-requirement macro's fixture (MC-26). The // notes state what
// each conversion shows; the tests in macros/requirement_test.go check them.
package Model {
	// a satisfy's part, with a page to link to
	part a {
		rep language "adoc" /*= Part a
		*/
	}

	// The requirement the details are shown of: a named and an unnamed
	// assumption, a required constraint (not an assumption), a satisfy
	// naming its satisfier, one asserting its owner, and a requirement
	// derived from it.
	requirement <'R-1'> req {
		rep language "adoc" /*= The requirement req

sysml-requirement::[]

sysml-requirement::[text=false,assumptions=false]
sysml-requirement::a[]
sysml-requirement::Nothing[]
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

	// Derived from req and deriving req2, so its details show one
	// requirement derived from and one deriving it, and the satisfy whose
	// subject is its owner.
	requirement <'R-2'> 'derived' {
		rep language "adoc" /*= The derived requirement

sysml-requirement::[]
sysml-requirement::Model::req[upstream=false,derived=false]
*/
		doc /*The derived shall do Y.*/
	}

	requirement <'R-3'> req2 {
		rep language "adoc" /*= Req2

sysml-requirement::'derived'[]
*/
		doc /*Req2 shall do Z.*/
	}

	// An unnamed requirement: no name paragraph, the text alone.
	requirement {
		rep language "adoc" /*sysml-requirement::[]*/
		doc /*An unnamed shall not.*/
	}

	// A requirement with no name, no text and no relationships: nothing to
	// show, the macro line is dropped.
	requirement {
		rep language "adoc" /*sysml-requirement::[]*/
	}

	// A name with markup characters, escaped in the details.
	requirement <'Q-1'> 'x<y' {
		doc /*Escaped shall be.*/
	}

	// Derivation, in either notation: the source end is the requirement
	// derived from, the target end the derived one.
	connection der1 : DerivationConnections::Derivation
		connect req to 'derived';
	#RequirementDerivation::derivation connection der2
		connect 'derived' to req2;

	// Satisfies: one naming its satisfier, one asserting its owner.
	satisfy req by a;
	part probe {
		satisfy req;
	}
}
