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
		{"own representations only", "R/e", "sysml-rep:[python]",
			`R::e: sysml-rep:[python]: R::e has no representation in language "python"`},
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
}

func TestRepBlockErrors(t *testing.T) {
	tr, ad := setupFixture(t, "rep")
	cases := []struct{ name, page, src, want string }{
		{"no language", "R/Engine", "sysml-rep::Engine[]",
			"R::Engine: sysml-rep::Engine[]: no language named; write sysml-rep::[<element>][<language>]"},
		{"no representation in the language", "R/Engine", "sysml-rep::Engine[ocl]",
			`R::Engine: sysml-rep::Engine[ocl]: R::Engine has no representation in language "ocl"`},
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
