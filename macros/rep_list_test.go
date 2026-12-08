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

func TestRepMemberList(t *testing.T) {
	tr, ad := setupFixture(t, "replists")
	t.Run("each item's text is its representation", func(t *testing.T) {
		out := convert(t, tr, ad, "R/Parts", "sysml-member-list::[adoc]")
		want := []string{
			"round and a < b",              // Wheel, its own representation, markup and all
			"Frame",                        // no representation, own or inherited: the default text
			"named R::Parts::Skid; see i1", // Skid; the macros in the body name the item's element
			"w = 2 * pi r",                 // Mount, monospace
			"round and a < b",              // w, inheriting Wheel's
			"f (Frame)",                    // Frame's usage: nothing to inherit, the default text
			"named R::Parts::s; see i1",    // s, inheriting Skid's: the macros see the usage, not the rep's owner
			"w = 2 * pi r",                 // m, inheriting Mount's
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
		// The macros in a rep body name the item's element — Skid, and
		// the usage s when the representation is inherited — and link
		// their pages from the page being converted (MC-18); i1 is read
		// relative to the item's element but linked from the page.
		page := pageAt(t, tr, "R/Parts")
		for _, c := range []struct{ name, dir string }{
			{"R::Parts::Skid", "R/Parts/Skid"},
			{"R::Parts::s", "R/Parts/s"},
			{"i1", "R/Iface/i1"},
		} {
			href, ok := tr.Href(page.ID, pageAt(t, tr, c.dir).ID)
			if !ok {
				t.Fatalf("no page at %s", c.dir)
			}
			if want := `<a href="` + href + `">` + c.name + `</a>`; !strings.Contains(out, want) {
				t.Errorf("output %q does not contain %q", out, want)
			}
		}
		// A link read from the item's element would lead from Skid's
		// page, one folder deeper.
		href, ok := tr.Href(pageAt(t, tr, "R/Parts/Skid").ID, pageAt(t, tr, "R/Iface/i1").ID)
		if !ok {
			t.Fatal("no page at R/Iface/i1")
		}
		if strings.Contains(out, `href="`+href+`"`) {
			t.Errorf("output %q links i1 from Skid's page, not the list's", out)
		}
		wantWarnings(t, ad, `R::Parts: sysml-member-list::[rep=adoc]: 2 of 8 list items have no representation in language "adoc"`)
	})
	t.Run("a language no item has, every item falls back", func(t *testing.T) {
		out := convert(t, tr, ad, "R/Parts", "sysml-member-list::[java]")
		want := []string{"Wheel", "Frame", "Skid", "Mount", "w (Wheel)", "f (Frame)", "s (Skid)", "m (Mount)"}
		if got := paragraphs(out); !slices.Equal(got, want) {
			t.Errorf("paragraphs = %q\nwant %q", got, want)
		}
		wantWarnings(t, ad, `R::Parts: sysml-member-list::[rep=java]: no list item has a representation in language "java"`)
	})
	t.Run("no rep attribute is the unchanged default", func(t *testing.T) {
		out := convert(t, tr, ad, "R/Parts", "sysml-member-list::[]")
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
		want := []string{"the p port, R::Iface::Box::p", "the p port, R::Iface::Box::p"}
		if got := paragraphs(out); !slices.Equal(got, want) {
			t.Errorf("paragraphs = %q\nwant %q", got, want)
		}
		// The qualified name in the body names the item's element —
		// Box's p, the feature the end connects — and links p's page
		// from the page the list is on (MC-18).
		href, ok := tr.Href(pageAt(t, tr, "R/Iface/y").ID, pageAt(t, tr, "R/Iface/Box/p").ID)
		if !ok {
			t.Fatal("no page at R/Iface/Box/p")
		}
		if want := `<a href="` + href + `">R::Iface::Box::p</a>`; !strings.Contains(out, want) {
			t.Errorf("output %q does not contain %q", out, want)
		}
		wantWarnings(t, ad)
	})
	t.Run("the end's feature's representation, the other end falls back", func(t *testing.T) {
		out := convert(t, tr, ad, "R/Iface/y", "sysml-iface-ends::c2[adoc]")
		want := []string{"the p port, R::Iface::Box::p", "y.s"}
		if got := paragraphs(out); !slices.Equal(got, want) {
			t.Errorf("paragraphs = %q\nwant %q", got, want)
		}
		wantWarnings(t, ad, `R::Iface::y: sysml-iface-ends::c2[rep=adoc]: 1 of 2 list items have no representation in language "adoc"`)
	})
	t.Run("depth is the second positional attribute, shaping the fallback", func(t *testing.T) {
		out := convert(t, tr, ad, "R/Iface/y", "sysml-iface-ends::c2[adoc, 1]")
		want := []string{"the p port, R::Iface::Box::p", "s"}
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
		want := []string{"the i1 connection, R::Iface::i1", "c2 -> y"}
		if got := paragraphs(out); !slices.Equal(got, want) {
			t.Errorf("paragraphs = %q\nwant %q", got, want)
		}
		// The qualified name in the body names the item's element — the
		// connection — and links i1's page from the page the list is on
		// (MC-18).
		href, ok := tr.Href(pageAt(t, tr, "R/Iface/Box").ID, pageAt(t, tr, "R/Iface/i1").ID)
		if !ok {
			t.Fatal("no page at R/Iface/i1")
		}
		if want := `<a href="` + href + `">R::Iface::i1</a>`; !strings.Contains(out, want) {
			t.Errorf("output %q does not contain %q", out, want)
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
		want := []string{"the requirement, R::Reqs::req"}
		if got := paragraphs(out); !slices.Equal(got, want) {
			t.Errorf("paragraphs = %q\nwant %q", got, want)
		}
		// The qualified name in the body names the item's element — req
		// — and links req's page from req3's page, the page the list is
		// on (MC-18); from req itself the name would stay unlinked.
		href, ok := tr.Href(pageAt(t, tr, "R/Reqs/req3").ID, pageAt(t, tr, "R/Reqs/req").ID)
		if !ok {
			t.Fatal("no page at R/Reqs/req")
		}
		if want := `<a href="` + href + `">R::Reqs::req</a>`; !strings.Contains(out, want) {
			t.Errorf("output %q does not contain %q", out, want)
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
		want := []string{"the derived one, R::Reqs::req3"}
		if got := paragraphs(out); !slices.Equal(got, want) {
			t.Errorf("paragraphs = %q\nwant %q", got, want)
		}
		// The qualified name in the body names the item's element —
		// req3 — and links req3's page from req's page (MC-18).
		href, ok := tr.Href(pageAt(t, tr, "R/Reqs/req").ID, pageAt(t, tr, "R/Reqs/req3").ID)
		if !ok {
			t.Fatal("no page at R/Reqs/req3")
		}
		if want := `<a href="` + href + `">R::Reqs::req3</a>`; !strings.Contains(out, want) {
			t.Errorf("output %q does not contain %q", out, want)
		}
		wantWarnings(t, ad)
	})
	t.Run("a requirement typed by a def shows the def's representation, inherited", func(t *testing.T) {
		out := convert(t, tr, ad, "R/Reqs/req", "sysml-derives::req2[adoc]")
		want := []string{"the base requirement, R::Reqs::req4"}
		if got := paragraphs(out); !slices.Equal(got, want) {
			t.Errorf("paragraphs = %q\nwant %q", got, want)
		}
		// The inherited representation's macros name the item's element
		// — req4, not RBase — and link req4's page from req's page.
		href, ok := tr.Href(pageAt(t, tr, "R/Reqs/req").ID, pageAt(t, tr, "R/Reqs/req4").ID)
		if !ok {
			t.Fatal("no page at R/Reqs/req4")
		}
		if want := `<a href="` + href + `">R::Reqs::req4</a>`; !strings.Contains(out, want) {
			t.Errorf("output %q does not contain %q", out, want)
		}
		wantWarnings(t, ad)
	})
}

func TestRepSatisfiedBy(t *testing.T) {
	tr, ad := setupFixture(t, "replists")
	t.Run("the satisfier's representation, the other falls back", func(t *testing.T) {
		out := convert(t, tr, ad, "R/Reqs/req", "sysml-satisfied-by::[adoc]")
		want := []string{"the satisfier, R::Reqs::sat", "bare"}
		if got := paragraphs(out); !slices.Equal(got, want) {
			t.Errorf("paragraphs = %q\nwant %q", got, want)
		}
		// The qualified name in the body names the item's element — sat
		// — and links sat's page from req's page (MC-18).
		href, ok := tr.Href(pageAt(t, tr, "R/Reqs/req").ID, pageAt(t, tr, "R/Reqs/sat").ID)
		if !ok {
			t.Fatal("no page at R/Reqs/sat")
		}
		if want := `<a href="` + href + `">R::Reqs::sat</a>`; !strings.Contains(out, want) {
			t.Errorf("output %q does not contain %q", out, want)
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
		want := []string{"the requirement, R::Reqs::req", "req2: The fallback shall do Y."}
		if got := paragraphs(out); !slices.Equal(got, want) {
			t.Errorf("paragraphs = %q\nwant %q", got, want)
		}
		// The qualified name in the body names the item's element — req
		// — and links req's page from sat's page, the page the list is
		// on (MC-18).
		href, ok := tr.Href(pageAt(t, tr, "R/Reqs/sat").ID, pageAt(t, tr, "R/Reqs/req").ID)
		if !ok {
			t.Fatal("no page at R/Reqs/req")
		}
		if want := `<a href="` + href + `">R::Reqs::req</a>`; !strings.Contains(out, want) {
			t.Errorf("output %q does not contain %q", out, want)
		}
		wantWarnings(t, ad, `R::Reqs::sat: sysml-satisfies::[rep=adoc]: 1 of 2 list items have no representation in language "adoc"`)
	})
	t.Run("rep overrides the doc attribute", func(t *testing.T) {
		out := convert(t, tr, ad, "R/Reqs/sat", "sysml-satisfies::[adoc, false]")
		want := []string{"the requirement, R::Reqs::req", "req2: The fallback shall do Y."}
		if got := paragraphs(out); !slices.Equal(got, want) {
			t.Errorf("paragraphs = %q\nwant %q", got, want)
		}
		wantWarnings(t, ad, `R::Reqs::sat: sysml-satisfies::[rep=adoc, doc=false]: 1 of 2 list items have no representation in language "adoc"`)
	})
	t.Run("an overridden doc value is not validated", func(t *testing.T) {
		out := convert(t, tr, ad, "R/Reqs/sat", "sysml-satisfies::[adoc, doc=bogus]")
		want := []string{"the requirement, R::Reqs::req", "req2: The fallback shall do Y."}
		if got := paragraphs(out); !slices.Equal(got, want) {
			t.Errorf("paragraphs = %q\nwant %q", got, want)
		}
		wantWarnings(t, ad, `R::Reqs::sat: sysml-satisfies::[rep=adoc, doc=bogus]: 1 of 2 list items have no representation in language "adoc"`)
	})
}

// A macro failing inside a rep item warns naming the page's element
// (MC-19), so the same macro shown by one representation on several items
// of one page gives identical warnings a renderer dedups to one (MC-7) —
// not one naming each item's element.
func TestRepFailureWarnsThePage(t *testing.T) {
	tr, ad := setupFixture(t, "replists")
	out := convert(t, tr, ad, "R/Warns", "sysml-member-list::[adoc]")
	if got := paragraphs(out); len(got) != 3 || got[0] != got[1] || got[1] != got[2] {
		t.Errorf("paragraphs = %q, want three identical failing items", got)
	}
	got := lastWarnings(t, ad)
	if len(got) != 3 {
		t.Fatalf("warnings %q, want three", got)
	}
	for i, w := range got {
		if want := `R::Warns: sysml-name:Nothing[]: the model has no element named "Nothing"`; w != want {
			t.Errorf("warning %d = %q, want %q", i, w, want)
		}
	}
}

func TestRepAssumptions(t *testing.T) {
	tr, ad := setupFixture(t, "replists")
	t.Run("the assumption's representation, one falls back", func(t *testing.T) {
		out := convert(t, tr, ad, "R/Reqs/holder", "sysml-assumptions::[adoc]")
		want := []string{"the named assumption, R::Reqs::holder::named", "the plain assumption", "bare3"}
		if got := paragraphs(out); !slices.Equal(got, want) {
			t.Errorf("paragraphs = %q\nwant %q", got, want)
		}
		// The qualified name in the body names the item's element — the
		// assumption — and links its page from holder's page, the page
		// the list is on (MC-18).
		href, ok := tr.Href(pageAt(t, tr, "R/Reqs/holder").ID, pageAt(t, tr, "R/Reqs/holder/named").ID)
		if !ok {
			t.Fatal("no page for the named assumption")
		}
		if want := `<a href="` + href + `">R::Reqs::holder::named</a>`; !strings.Contains(out, want) {
			t.Errorf("output %q does not contain %q", out, want)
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

// A representation body's AsciiDoc header splits a rep item (MC-33): the
// header's title is the item's text and the content after it the item's
// attached blocks, the macros in both describing the item's element. A body
// without a header gives the item the {empty} line and attaches the whole
// body as its blocks. The same header line is the element's page title
// (PG-10). The // notes in testdata/repheader state the expectations.
func TestRepHeaderItems(t *testing.T) {
	tr, ad := setupFixture(t, "repheader")
	t.Run("the header's title is the item's text, the content its attached block", func(t *testing.T) {
		out := convert(t, tr, ad, "H/Parts", "sysml-member-list::[adoc]")
		want := []string{
			"Round wheel, < 4 kg",       // Wheel, its header's title, markup processed and < escaped
			"identity: H::Parts::Wheel", // the attached block's item, naming the item's element
			"A cap",                     // Cap, a header-only body: the title, nothing attached
			"bold bolt",                 // Bolt, no header: the {empty} line, the body attached
			"a sturdy nut",              // Nut, no header: the {empty} line, the blocks attached
			"material: steel",           // the second attached block
			"None",                      // no representation: the default text
			"Round wheel, < 4 kg",       // w, inheriting Wheel's header body
			"identity: H::Parts::w",     // the attached block names the usage, not the rep's owner
		}
		if got := paragraphs(out); !slices.Equal(got, want) {
			t.Errorf("paragraphs = %q\nwant %q", got, want)
		}
		if !strings.Contains(out, "<strong>bold</strong> bolt") {
			t.Errorf("output %q lacks the headerless representation", out)
		}
		// The attached block is inside the item: the title's <li> holds
		// the nested list, and the identity names link the item
		// element's pages from the page the list is on (MC-18).
		flat := strings.ReplaceAll(out, "\n", "")
		for _, c := range []struct{ name, dir string }{
			{"H::Parts::Wheel", "H/Parts/Wheel"},
			{"H::Parts::w", "H/Parts/w"},
		} {
			href, ok := tr.Href(pageAt(t, tr, "H/Parts").ID, pageAt(t, tr, c.dir).ID)
			if !ok {
				t.Fatalf("no page at %s", c.dir)
			}
			if want := `<p>identity: <a href="` + href + `">` + c.name + `</a></p>`; !strings.Contains(flat, want) {
				t.Errorf("output %q does not contain %q", flat, want)
			}
		}
		// A body without a header gives the item the {empty} line and
		// attaches the blocks: the empty paragraph, then the processed
		// body's own block structure.
		for _, c := range []struct{ item, block string }{
			{`<li><p></p><div class="paragraph"><p><strong>bold</strong> bolt</p></div></li>`, "Bolt"},
			{`<li><p></p><div class="paragraph"><p>a <strong>sturdy</strong> nut</p></div><div class="ulist"><ul><li><p>material: steel</p></li></ul></div></li>`, "Nut"},
		} {
			if !strings.Contains(flat, c.item) {
				t.Errorf("%s's item %q lacks the {empty} line and its attached blocks", c.block, flat)
			}
		}
		wantWarnings(t, ad, `H::Parts: sysml-member-list::[rep=adoc]: 1 of 6 list items have no representation in language "adoc"`)
	})
	t.Run("the attached block is the item's block, not a sibling", func(t *testing.T) {
		out := convert(t, tr, ad, "H/Parts", "sysml-member-list::[adoc]")
		flat := strings.ReplaceAll(out, "\n", "")
		i := strings.Index(flat, `<li><p><strong>Round</strong> wheel, &lt; 4 kg</p>`)
		if i < 0 {
			t.Fatalf("output %q lacks Wheel's item", flat)
		}
		end := strings.Index(flat[i:], "</li>")
		if end < 0 {
			t.Fatal("no </li>")
		}
		item := flat[i : i+end]
		if !strings.Contains(item, `<div class="ulist"><ul><li>`) || !strings.Contains(item, "<strong>Round</strong>") {
			t.Errorf("Wheel's item %q lacks the attached list or the processed title", item)
		}
		lastWarnings(t, ad) // the warning is checked above; discard the repeat
	})
	t.Run("the connection's header body, on Box's page", func(t *testing.T) {
		out := convert(t, tr, ad, "H/Iface/Box", "sysml-ifaces::[adoc]")
		want := []string{"The main interface", "joins H::Iface::i1"}
		if got := paragraphs(out); !slices.Equal(got, want) {
			t.Errorf("paragraphs = %q\nwant %q", got, want)
		}
		href, ok := tr.Href(pageAt(t, tr, "H/Iface/Box").ID, pageAt(t, tr, "H/Iface/i1").ID)
		if !ok {
			t.Fatal("no page at H/Iface/i1")
		}
		if want := `<p>joins <a href="` + href + `">H::Iface::i1</a></p>`; !strings.Contains(strings.ReplaceAll(out, "\n", ""), want) {
			t.Errorf("output %q does not contain %q", out, want)
		}
		wantWarnings(t, ad)
	})
}
