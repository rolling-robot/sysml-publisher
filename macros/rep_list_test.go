// Copyright 2026 Petr Mukhachev
// SPDX-License-Identifier: MIT

package macros

import (
	"slices"
	"strings"
	"testing"

	asciidoctor "github.com/rolling-robot/asciidoctorg"
)

// The rep attribute of the list macros (MC-33). The // notes in
// testdata/replists state the expectations.

// lastWarnings reads and clears the warnings of the conversions so far.
func lastWarnings(t *testing.T, ad *asciidoctor.Asciidoctor) []string {
	t.Helper()
	ws := recorded[ad]
	out := make([]string, len(*ws))
	for i, w := range *ws {
		out[i] = w.String()
	}
	*ws = nil
	return out
}

// wantWarnings checks the conversion's warnings, exact lines without a
// location (the renderer adds it).
func wantWarnings(t *testing.T, ad *asciidoctor.Asciidoctor, want ...string) {
	t.Helper()
	if got := lastWarnings(t, ad); !slices.Equal(got, want) {
		t.Errorf("warnings %q\nwant %q", got, want)
	}
}

func TestRepMembersList(t *testing.T) {
	tr, ad := setupFixture(t, "replists")
	t.Run("each item's text is its representation", func(t *testing.T) {
		out := convert(t, tr, ad, "R/Parts", "sysml-members-list::[adoc]")
		want := []string{
			"round and a < b",      // Wheel, its own representation, markup and all
			"Frame",                // no representation, own or inherited: the default text
			"named R::Parts::Skid", // Skid; the sysml-name in the body names the item's element
			"w = 2 * pi r",         // Mount, monospace
			"round and a < b",      // w, inheriting Wheel's
			"f (Frame)",            // Frame's usage: nothing to inherit, the default text
			"named R::Parts::s",    // s, inheriting Skid's: the macros see the usage, not the rep's owner
			"w = 2 * pi r",         // m, inheriting Mount's
		}
		if got := paragraphs(out); !slices.Equal(got, want) {
			t.Errorf("paragraphs = %q\nwant %q", got, want)
		}
		// The markup is processed, the literal text escaped.
		if !strings.Contains(out, "<strong>round</strong> and a &lt; b") {
			t.Errorf("output %q lacks the processed and escaped representation", out)
		}
		if !strings.Contains(out, "<code>w = 2 * pi r</code>") {
			t.Errorf("output %q lacks the monospace representation", out)
		}
		// An item's representation is not linked; the fallback name is,
		// when the element has a page.
		if strings.Contains(out, ">Wheel</a>") || strings.Contains(out, ">f</a>") {
			t.Errorf("output %q links a rep item or an unpageable fallback", out)
		}
		wantWarnings(t, ad, `R::Parts: sysml-members-list::[rep=adoc]: 2 of 8 list items have no representation in language "adoc"`)
	})
	t.Run("a language no item has, every item falls back", func(t *testing.T) {
		out := convert(t, tr, ad, "R/Parts", "sysml-members-list::[java]")
		want := []string{"Wheel", "Frame", "Skid", "Mount", "w (Wheel)", "f (Frame)", "s (Skid)", "m (Mount)"}
		if got := paragraphs(out); !slices.Equal(got, want) {
			t.Errorf("paragraphs = %q\nwant %q", got, want)
		}
		wantWarnings(t, ad, `R::Parts: sysml-members-list::[rep=java]: no list item has a representation in language "java"`)
	})
	t.Run("no rep attribute is the unchanged default", func(t *testing.T) {
		out := convert(t, tr, ad, "R/Parts", "sysml-members-list::[]")
		want := []string{"Wheel", "Frame", "Skid", "Mount", "w (Wheel)", "f (Frame)", "s (Skid)", "m (Mount)"}
		if got := paragraphs(out); !slices.Equal(got, want) {
			t.Errorf("paragraphs = %q\nwant %q", got, want)
		}
		if strings.Count(out, "<a href=") != 6 {
			t.Errorf("output %q, want the six pageable members linked", out)
		}
		wantWarnings(t, ad)
	})
}

func TestRepIfaceEnds(t *testing.T) {
	tr, ad := setupFixture(t, "replists")
	t.Run("both ends chain to Box's p, so both show its representation", func(t *testing.T) {
		out := convert(t, tr, ad, "R/Iface/y", "sysml-iface-ends::i1[adoc]")
		want := []string{"the p port", "the p port"}
		if got := paragraphs(out); !slices.Equal(got, want) {
			t.Errorf("paragraphs = %q\nwant %q", got, want)
		}
		wantWarnings(t, ad)
	})
	t.Run("the end's feature's representation, the other end falls back", func(t *testing.T) {
		out := convert(t, tr, ad, "R/Iface/y", "sysml-iface-ends::c2[adoc]")
		want := []string{"the p port", "y.s"}
		if got := paragraphs(out); !slices.Equal(got, want) {
			t.Errorf("paragraphs = %q\nwant %q", got, want)
		}
		wantWarnings(t, ad, `R::Iface::y: sysml-iface-ends::c2[rep=adoc]: 1 of 2 list items have no representation in language "adoc"`)
	})
	t.Run("depth is the second positional attribute, shaping the fallback", func(t *testing.T) {
		out := convert(t, tr, ad, "R/Iface/y", "sysml-iface-ends::c2[adoc, 1]")
		want := []string{"the p port", "s"}
		if got := paragraphs(out); !slices.Equal(got, want) {
			t.Errorf("paragraphs = %q\nwant %q", got, want)
		}
		wantWarnings(t, ad, `R::Iface::y: sysml-iface-ends::c2[rep=adoc, depth=1]: 1 of 2 list items have no representation in language "adoc"`)
	})
	t.Run("no rep attribute is the unchanged default", func(t *testing.T) {
		out := convert(t, tr, ad, "R/Iface/y", "sysml-iface-ends::c2[]")
		want := []string{"x.p", "y.s"}
		if got := paragraphs(out); !slices.Equal(got, want) {
			t.Errorf("paragraphs = %q\nwant %q", got, want)
		}
		wantWarnings(t, ad)
	})
}

func TestRepIfaces(t *testing.T) {
	tr, ad := setupFixture(t, "replists")
	t.Run("the connection's representation, one connection falls back", func(t *testing.T) {
		out := convert(t, tr, ad, "R/Iface/Box", "sysml-ifaces::[adoc]")
		want := []string{"the i1 connection", "c2 -> y"}
		if got := paragraphs(out); !slices.Equal(got, want) {
			t.Errorf("paragraphs = %q\nwant %q", got, want)
		}
		wantWarnings(t, ad, `R::Iface::Box: sysml-ifaces::[rep=adoc]: 1 of 2 list items have no representation in language "adoc"`)
	})
	t.Run("no rep attribute is the unchanged default", func(t *testing.T) {
		out := convert(t, tr, ad, "R/Iface/y", "sysml-ifaces::[]")
		want := []string{"c1 -> z", "c2 -> Box"}
		if got := paragraphs(out); !slices.Equal(got, want) {
			t.Errorf("paragraphs = %q\nwant %q", got, want)
		}
		wantWarnings(t, ad)
	})
}

func TestRepDerivedFrom(t *testing.T) {
	tr, ad := setupFixture(t, "replists")
	t.Run("the derived-from requirement's representation", func(t *testing.T) {
		out := convert(t, tr, ad, "R/Reqs/req3", "sysml-derived-from::[adoc]")
		want := []string{"the requirement"}
		if got := paragraphs(out); !slices.Equal(got, want) {
			t.Errorf("paragraphs = %q\nwant %q", got, want)
		}
		wantWarnings(t, ad)
	})
	t.Run("a requirement without one falls back", func(t *testing.T) {
		out := convert(t, tr, ad, "R/Reqs/req4", "sysml-derived-from::[adoc]")
		want := []string{"req2"}
		if got := paragraphs(out); !slices.Equal(got, want) {
			t.Errorf("paragraphs = %q\nwant %q", got, want)
		}
		wantWarnings(t, ad, `R::Reqs::req4: sysml-derived-from::[adoc]: no list item has a representation in language "adoc"`)
	})
}

func TestRepDerives(t *testing.T) {
	tr, ad := setupFixture(t, "replists")
	t.Run("the deriving requirement's representation", func(t *testing.T) {
		out := convert(t, tr, ad, "R/Reqs/req", "sysml-derives::[adoc]")
		want := []string{"the derived one"}
		if got := paragraphs(out); !slices.Equal(got, want) {
			t.Errorf("paragraphs = %q\nwant %q", got, want)
		}
		wantWarnings(t, ad)
	})
	t.Run("a requirement typed by a def shows the def's representation, inherited", func(t *testing.T) {
		out := convert(t, tr, ad, "R/Reqs/req", "sysml-derives::req2[adoc]")
		want := []string{"the base requirement"}
		if got := paragraphs(out); !slices.Equal(got, want) {
			t.Errorf("paragraphs = %q\nwant %q", got, want)
		}
		wantWarnings(t, ad)
	})
}

func TestRepSatisfiedBy(t *testing.T) {
	tr, ad := setupFixture(t, "replists")
	t.Run("the satisfier's representation, the other falls back", func(t *testing.T) {
		out := convert(t, tr, ad, "R/Reqs/req", "sysml-satisfied-by::[adoc]")
		want := []string{"the satisfier", "bare"}
		if got := paragraphs(out); !slices.Equal(got, want) {
			t.Errorf("paragraphs = %q\nwant %q", got, want)
		}
		wantWarnings(t, ad, `R::Reqs::req: sysml-satisfied-by::[adoc]: 1 of 2 list items have no representation in language "adoc"`)
	})
	t.Run("a language no item has, every item falls back", func(t *testing.T) {
		out := convert(t, tr, ad, "R/Reqs/req", "sysml-satisfied-by::[java]")
		want := []string{"sat", "bare"}
		if got := paragraphs(out); !slices.Equal(got, want) {
			t.Errorf("paragraphs = %q\nwant %q", got, want)
		}
		wantWarnings(t, ad, `R::Reqs::req: sysml-satisfied-by::[java]: no list item has a representation in language "java"`)
	})
}

func TestRepSatisfies(t *testing.T) {
	tr, ad := setupFixture(t, "replists")
	t.Run("the satisfied requirement's representation, the other falls back with its doc", func(t *testing.T) {
		out := convert(t, tr, ad, "R/Reqs/sat", "sysml-satisfies::[adoc]")
		want := []string{"the requirement", "req2: The fallback shall do Y."}
		if got := paragraphs(out); !slices.Equal(got, want) {
			t.Errorf("paragraphs = %q\nwant %q", got, want)
		}
		wantWarnings(t, ad, `R::Reqs::sat: sysml-satisfies::[rep=adoc]: 1 of 2 list items have no representation in language "adoc"`)
	})
	t.Run("rep overrides the doc attribute", func(t *testing.T) {
		out := convert(t, tr, ad, "R/Reqs/sat", "sysml-satisfies::[adoc, false]")
		want := []string{"the requirement", "req2: The fallback shall do Y."}
		if got := paragraphs(out); !slices.Equal(got, want) {
			t.Errorf("paragraphs = %q\nwant %q", got, want)
		}
		wantWarnings(t, ad, `R::Reqs::sat: sysml-satisfies::[rep=adoc, doc=false]: 1 of 2 list items have no representation in language "adoc"`)
	})
	t.Run("an overridden doc value is not validated", func(t *testing.T) {
		out := convert(t, tr, ad, "R/Reqs/sat", "sysml-satisfies::[adoc, doc=bogus]")
		want := []string{"the requirement", "req2: The fallback shall do Y."}
		if got := paragraphs(out); !slices.Equal(got, want) {
			t.Errorf("paragraphs = %q\nwant %q", got, want)
		}
		wantWarnings(t, ad, `R::Reqs::sat: sysml-satisfies::[rep=adoc, doc=bogus]: 1 of 2 list items have no representation in language "adoc"`)
	})
}

func TestRepAssumptions(t *testing.T) {
	tr, ad := setupFixture(t, "replists")
	t.Run("the assumption's representation, one falls back", func(t *testing.T) {
		out := convert(t, tr, ad, "R/Reqs/holder", "sysml-assumptions::[adoc]")
		want := []string{"the named assumption", "the plain assumption", "bare3"}
		if got := paragraphs(out); !slices.Equal(got, want) {
			t.Errorf("paragraphs = %q\nwant %q", got, want)
		}
		wantWarnings(t, ad, `R::Reqs::holder: sysml-assumptions::[adoc]: 1 of 3 list items have no representation in language "adoc"`)
	})
	t.Run("no rep attribute is the unchanged default", func(t *testing.T) {
		out := convert(t, tr, ad, "R/Reqs/holder", "sysml-assumptions::[]")
		want := []string{"named", "bare3"}
		if got := paragraphs(out); !slices.Equal(got, want) {
			t.Errorf("paragraphs = %q\nwant %q", got, want)
		}
		wantWarnings(t, ad)
	})
}
