// Copyright 2026 Petr Mukhachev
// SPDX-License-Identifier: MIT

package macros

import (
	"strings"
	"testing"

	asciidoctor "github.com/rolling-robot/asciidoctorg"
)

// The expectations are the // notes in testdata/rep/rep.sysml.
func TestRep(t *testing.T) {
	tr, ad := setupFixture(t, "rep")
	// E's body names E, and the name links E's page from the page the
	// rep is shown on (MC-18) — not from E, its context (MC-2).
	hrefE, ok := tr.Href(pageAt(t, tr, "R/e").ID, pageAt(t, tr, "R/Engine").ID)
	if !ok {
		t.Fatal("no page for Engine")
	}
	cases := []struct{ name, page, src, want string }{
		{"own element", "R/Engine", "sysml-rep:[python]", "power = torque * speed"},
		{"quoted language", "R/Engine", `sysml-rep:["python"]`, "power = torque * speed"},
		{"any letter case, several joined in order", "R/Engine", "sysml-rep:[LATEX]", "P = \\tau \\omega\n\\omega = 2 \\pi n"},
		{"inline AsciiDoc processed", "R/Engine", "sysml-rep:[md]",
			"<strong>bold</strong> and <em>em</em> and a &lt; b"},
		// On Engine's own page the name stays unlinked (MC-18).
		{"a sysml-name inside runs and names the body's element", "R/Engine", "sysml-rep:[sayname]", "Named: Engine"},
		{"a target's body names the target, not the page", "R/e", "sysml-rep:E[sayname]",
			`Named: <a href="` + hrefE + `">Engine</a>`},
		{"another element, the < and > escaped as source", "R/Engine", "sysml-rep:Other[ocl]", "self.mass &gt; 0 and a &lt; b"},
		{"qualified name", "R/Engine", "sysml-rep:R::Other[OCL]", "self.mass &gt; 0 and a &lt; b"},
		{"short name, from a usage's page", "R/e", "sysml-rep:E[python]", "power = torque * speed"},
		{"inherited representation when the element owns none", "R/e", "sysml-rep:[python]", "power = torque * speed"},
		{"inherited representations joined in order", "R/e", "sysml-rep:[LATEX]", "P = \\tau \\omega\n\\omega = 2 \\pi n"},
		{"an inherited body names the element it is shown for", "R/e", "sysml-rep:[sayname]", "Named: e"},
		{"the nearest inherited representation, not a farther one", "R/Engine", "sysml-rep:m[chain]", "mid"},
		{"the walk past an owner without the language", "R/Engine", "sysml-rep:n[chain]", "base"},
	}
	for _, c := range cases {
		t.Run(c.name, func(t *testing.T) {
			out, err := ad.Convert("Rep: "+c.src+".", &asciidoctor.Options{Attributes: Attributes(pageAt(t, tr, c.page).ID)})
			if err != nil {
				t.Fatal(err)
			}
			if want := "<p>Rep: " + c.want + ".</p>"; !strings.Contains(out, want) {
				t.Errorf("output %q does not contain %q", out, want)
			}
		})
	}
}

func TestRepErrors(t *testing.T) {
	tr, ad := setupFixture(t, "rep")
	cases := []struct{ name, page, src, want string }{
		{"no representation own or inherited", "R/e", "sysml-rep:[ocl]",
			`R::e: sysml-rep:[ocl]: R::e has no representation in language "ocl", own or inherited`},
		{"no language", "R/Engine", "sysml-rep:Other[]",
			"R::Engine: sysml-rep:Other[]: no language named; write sysml-rep:[<element>][<language>]"},
		{"unknown element", "R/Engine", "sysml-rep:Nothing[ocl]",
			`R::Engine: sysml-rep:Nothing[ocl]: the model has no element named "Nothing"`},
	}
	for _, c := range cases {
		t.Run(c.name, func(t *testing.T) {
			mustFail(t, ad, c.src, Attributes(pageAt(t, tr, c.page).ID), c.want)
		})
	}
}

// The block macro sysml-rep::[<element>][<language>] (MC-27): the same
// representations the inline one shows, each parsed as AsciiDoc into an
// open block of role sysml-rep; macros in the body describe the element
// the representations belong to.
func TestRepBlock(t *testing.T) {
	tr, ad := setupFixture(t, "rep")
	t.Run("both representations in order", func(t *testing.T) {
		out, err := ad.Convert("sysml-rep::[adoc]", &asciidoctor.Options{Attributes: Attributes(pageAt(t, tr, "R/Manual").ID)})
		if err != nil {
			t.Fatal(err)
		}
		if !strings.Contains(out, `<div class="openblock sysml-rep">`) {
			t.Errorf("output %q is not an open block of role sysml-rep", out)
		}
		for _, want := range []string{
			// The macro inside describes the body's element, unlinked on
			// its own page (MC-18); the "a < b" is escaped text.
			"<p>The torque is Manual's own, a &lt; b.</p>",
			"<p>first</p>", "<p>second</p>",
			"<p>Another paragraph.</p>",
		} {
			if !strings.Contains(out, want) {
				t.Errorf("output %q does not contain %q", out, want)
			}
		}
		if got := strings.Count(out, "<ul>"); got != 1 {
			t.Errorf("output %q has %d lists, want 1", out, got)
		}
	})
	t.Run("quoted language", func(t *testing.T) {
		out, err := ad.Convert(`sysml-rep::["adoc"]`, &asciidoctor.Options{Attributes: Attributes(pageAt(t, tr, "R/Manual").ID)})
		if err != nil {
			t.Fatal(err)
		}
		if !strings.Contains(out, "Another paragraph.") {
			t.Errorf("output %q does not contain %q", out, "Another paragraph.")
		}
	})
	t.Run("another element, macros see the body's element", func(t *testing.T) {
		out, err := ad.Convert("sysml-rep::Manual[adoc]", &asciidoctor.Options{Attributes: Attributes(pageAt(t, tr, "R/Engine").ID)})
		if err != nil {
			t.Fatal(err)
		}
		// Manual is the body's element, not the page's Engine, so the
		// sysml-name inside names Manual — and links it from the page,
		// not from Manual (MC-18).
		href, ok := tr.Href(pageAt(t, tr, "R/Engine").ID, pageAt(t, tr, "R/Manual").ID)
		if !ok {
			t.Fatal("no page for Manual")
		}
		if want := `<p>The torque is <a href="` + href + `">Manual</a>'s own, a &lt; b.</p>`; !strings.Contains(out, want) {
			t.Errorf("output %q does not contain %q", out, want)
		}
	})
	t.Run("an inherited representation, macros see the usage", func(t *testing.T) {
		out, err := ad.Convert("sysml-rep::[adoc]", &asciidoctor.Options{Attributes: Attributes(pageAt(t, tr, "R/e").ID)})
		if err != nil {
			t.Fatal(err)
		}
		// e owns no adoc; Engine's adoc body is the nearest inherited one,
		// and the sysml-rep:[md] in it reads Engine's md body for e too.
		if want := `<p>The engine. Marked: <strong>bold</strong> and <em>em</em> and a &lt; b.</p>`; !strings.Contains(out, want) {
			t.Errorf("output %q does not contain %q", out, want)
		}
	})
}

func TestRepBlockErrors(t *testing.T) {
	tr, ad := setupFixture(t, "rep")
	cases := []struct{ name, page, src, want string }{
		{"no language", "R/Engine", "sysml-rep::Engine[]",
			"R::Engine: sysml-rep::Engine[]: no language named; write sysml-rep::[<element>][<language>]"},
		{"no representation in the language", "R/Engine", "sysml-rep::Engine[ocl]",
			`R::Engine: sysml-rep::Engine[ocl]: R::Engine has no representation in language "ocl", own or inherited`},
		{"unknown element", "R/Engine", "sysml-rep::Nothing[adoc]",
			`R::Engine: sysml-rep::Nothing[adoc]: the model has no element named "Nothing"`},
	}
	for _, c := range cases {
		t.Run(c.name, func(t *testing.T) {
			mustFail(t, ad, c.src, Attributes(pageAt(t, tr, c.page).ID), c.want)
		})
	}
}

// The macros in a sysml-doc body describe the element the docs belong to
// (MC-10), not the page's element.
func TestDocBodyContext(t *testing.T) {
	tr, ad := setupFixture(t, "rep")
	out, err := ad.Convert("sysml-doc::Other[]", &asciidoctor.Options{Attributes: Attributes(pageAt(t, tr, "R/Engine").ID)})
	if err != nil {
		t.Fatal(err)
	}
	if want := "<p>Named: Other</p>"; !strings.Contains(out, want) {
		t.Errorf("output %q does not contain %q", out, want)
	}
}

// repHeader splits a representation body at its AsciiDoc header (MC-33),
// the same line the page rendering reads for the page title (PG-10); a body
// without one answers header false.
func TestRepHeader(t *testing.T) {
	cases := []struct {
		name      string
		body      string
		wantTitle string
		wantRest  string
		wantOK    bool
	}{
		{"title and content", "= Round\n\n- a\n- b\n", "Round", "\n- a\n- b\n", true},
		{"blank lines before the title, as Asciidoctor skips them", "\n \n= Round\n- a", "Round", "- a", true},
		{"tab after the marker", "=\tRound", "Round", "", true},
		{"trailing spaces of the body", "= A cap ", "A cap", "", true},
		{"no header is all blocks", "*bold* bolt", "", "", false},
		{"blank lines only are no header", "  \n\n", "", "", false},
		{"no space after the marker is no header", "=Round", "", "", false},
		{"two markers are a section, not the title", "== Round\n- a", "", "", false},
		{"a lone marker is no header", "= \n- a", "", "", false},
		{"a closing marker of the opening's length is stripped", "= Round =\n- a", "Round", "- a", true},
		{"a closing marker needs whitespace before it", "= Round=", "Round=", "", true},
		{"a closing marker of another length stays", "= Round ==\n- a", "Round ==", "- a", true},
		{"a closing marker with nothing before it is text", "= =\n- a", "=", "- a", true},
	}
	for _, c := range cases {
		t.Run(c.name, func(t *testing.T) {
			title, rest, ok := repHeader(c.body)
			if title != c.wantTitle || rest != c.wantRest || ok != c.wantOK {
				t.Errorf("repHeader(%q) = (%q, %q, %v)\nwant (%q, %q, %v)",
					c.body, title, rest, ok, c.wantTitle, c.wantRest, c.wantOK)
			}
		})
	}
}
