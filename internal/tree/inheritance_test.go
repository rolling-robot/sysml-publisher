// Copyright 2026 Petr Mukhachev
// SPDX-License-Identifier: MIT

package tree

import (
	"strings"
	"testing"
)

// The adoc library's inheritance (PG-7): an element annotated #adoc
// specializes its kind's adoc definition through the semantic metadata's
// base type, and inherits its asciidoc skeleton; a definition's implied
// subclassification exports nowhere, so an annotated definition inherits
// nothing (AGENTS.md §13).
func TestSemanticMetadataInheritance(t *testing.T) {
	tr := build(t, "adoc")

	t.Run("an annotated usage inherits the kind's skeleton", func(t *testing.T) {
		for _, c := range []struct{ dir, body string }{
			{"Model/p", "sysml-doc::[]"},
			{"Model/a", "sysml-members-list::[]"},
			{"Model/r", "sysml-satisfied-by::[]"},
			{"Model/sys/i", "sysml-iface-ends::[]"},
		} {
			n := page(t, tr, c.dir)
			if len(n.Inherited) != 1 || !strings.Contains(n.Inherited[0].Body, c.body) {
				t.Errorf("%s: reps %+v, want the one inherited skeleton with %q", c.dir, n.Inherited, c.body)
			}
		}
	})

	t.Run("an unannotated usage typed by an adoc definition inherits too", func(t *testing.T) {
		n := page(t, tr, "Model/unannotated")
		if len(n.Inherited) != 1 || !strings.Contains(n.Inherited[0].Body, "sysml-doc::[]") {
			t.Errorf("unannotated: reps %+v, want the inherited AdocPart skeleton", n.Inherited)
		}
	})

	t.Run("a satisfy usage takes no page from the skeleton", func(t *testing.T) {
		// The satisfy references the annotated requirement r, so its
		// derived type would carry AdocRequirement; the walk skips it
		// (PG-7).
		for _, n := range tr.Pages {
			if n.Unnamed {
				t.Errorf("unnamed page %q: the satisfy got one from the skeleton", n.Dir)
			}
		}
	})

	t.Run("an annotated definition gets no representation and no page yet", func(t *testing.T) {
		// PD's implied subclassification of AdocPart exports nowhere
		// (AGENTS.md §13), so it keeps no representation; an element with
		// none is pruned (PT-4).
		for _, n := range tr.Pages {
			if n.Name == "PD" {
				t.Errorf("PD has a page: %+v, want none: the implied subclassification exports nowhere", n)
			}
		}
	})
}
