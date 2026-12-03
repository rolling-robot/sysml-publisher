// Copyright 2026 Petr Mukhachev
// SPDX-License-Identifier: MIT

package macros

import (
	"html"
	"reflect"
	"regexp"
	"strings"
	"testing"

	asciidoctor "github.com/rolling-robot/asciidoctorg"
	"github.com/rolling-robot/sysml-publisher/internal/tree"
)

// pTexts is a conversion's paragraphs and list items as plain text, tags
// stripped, in order: the sections of a sysml-requirement block read as
// their labels and items.
var pTexts = regexp.MustCompile(`<p>(.*?)</p>`)

func paragraphs(out string) []string {
	var got []string
	for _, m := range pTexts.FindAllStringSubmatch(out, -1) {
		text := regexp.MustCompile(`<[^>]*>`).ReplaceAllString(m[1], "")
		got = append(got, html.UnescapeString(strings.TrimSpace(text)))
	}
	return got
}

// convert converts src on the page of dir of the requirements fixture.
func convert(t *testing.T, tr *tree.Tree, ad *asciidoctor.Asciidoctor, dir, src string) string {
	t.Helper()
	out, err := ad.Convert(src, &asciidoctor.Options{Attributes: Attributes(pageAt(t, tr, dir).ID)})
	if err != nil {
		t.Fatalf("conversion failed: %v", err)
	}
	return out
}

// The details of the page's requirement: the name, the text, and a section
// per kind of fact, each its own list (MC-26). The // notes in
// testdata/requirements state the expectations.
func TestRequirement(t *testing.T) {
	tr, ad := setupFixture(t, "requirements")
	t.Run("every section", func(t *testing.T) {
		out := convert(t, tr, ad, "Model/req", "sysml-requirement::[]")
		want := []string{
			"req", "The system shall do X.",
			"Satisfied by", "a", "probe",
			"Assumptions", "c2",
			"Derived requirements", "derived",
		}
		if got := paragraphs(out); !reflect.DeepEqual(got, want) {
			t.Errorf("paragraphs = %q\nwant %q", got, want)
		}
		// No section for requirements req derives from: it derives from none.
		if strings.Contains(out, "Derived from") {
			t.Errorf("output %q shows an empty section", out)
		}
		// The satisfying parts link to their pages (MC-18).
		for _, href := range []string{`<a href="../a/index.html">a</a>`, `<a href="../probe/index.html">probe</a>`} {
			if !strings.Contains(out, href) {
				t.Errorf("output %q lacks the link %q", out, href)
			}
		}
	})
	t.Run("hidden sections", func(t *testing.T) {
		out := convert(t, tr, ad, "Model/req", "sysml-requirement::[text=false,assumptions=false]")
		want := []string{
			"req",
			"Satisfied by", "a", "probe",
			"Derived requirements", "derived",
		}
		if got := paragraphs(out); !reflect.DeepEqual(got, want) {
			t.Errorf("paragraphs = %q\nwant %q", got, want)
		}
	})
	t.Run("one section hidden", func(t *testing.T) {
		out := convert(t, tr, ad, "Model/req", "sysml-requirement::[satisfiedBy=off]")
		want := []string{
			"req", "The system shall do X.",
			"Assumptions", "c2",
			"Derived requirements", "derived",
		}
		if got := paragraphs(out); !reflect.DeepEqual(got, want) {
			t.Errorf("paragraphs = %q\nwant %q", got, want)
		}
	})
	t.Run("an assumption without a name is left out", func(t *testing.T) {
		// The unnamed assumption has no readable documentation (AGENTS.md
		// §13), so it shows nothing.
		out := convert(t, tr, ad, "Model/req", "sysml-requirement::[text=false]")
		want := []string{
			"req",
			"Satisfied by", "a", "probe",
			"Assumptions", "c2",
			"Derived requirements", "derived",
		}
		if got := paragraphs(out); !reflect.DeepEqual(got, want) {
			t.Errorf("paragraphs = %q\nwant %q", got, want)
		}
	})
}

// A target names the requirement, its own page or another's (MC-15), and
// the details link to the pages of the other elements (MC-18).
func TestRequirementTarget(t *testing.T) {
	tr, ad := setupFixture(t, "requirements")
	t.Run("the requirement derived from another, on its page", func(t *testing.T) {
		out := convert(t, tr, ad, "Model/derived", "sysml-requirement::[]")
		want := []string{
			"derived", "The derived shall do Y.",
			"Derived from", "req",
			"Derived requirements", "req2",
		}
		if got := paragraphs(out); !reflect.DeepEqual(got, want) {
			t.Errorf("paragraphs = %q\nwant %q", got, want)
		}
	})
	t.Run("another requirement, by qualified name, sections hidden", func(t *testing.T) {
		out := convert(t, tr, ad, "Model/derived", "sysml-requirement::Model::req[upstream=false,derived=false]")
		want := []string{
			"req", "The system shall do X.",
			"Satisfied by", "a", "probe",
			"Assumptions", "c2",
		}
		if got := paragraphs(out); !reflect.DeepEqual(got, want) {
			t.Errorf("paragraphs = %q\nwant %q", got, want)
		}
	})
	t.Run("by quoted name, from another page, linked", func(t *testing.T) {
		out := convert(t, tr, ad, "Model/req2", "sysml-requirement::'derived'[]")
		want := []string{
			"derived", "The derived shall do Y.",
			"Derived from", "req",
			"Derived requirements", "req2",
		}
		if got := paragraphs(out); !reflect.DeepEqual(got, want) {
			t.Errorf("paragraphs = %q\nwant %q", got, want)
		}
		if !strings.Contains(out, `<a href="../derived/index.html">derived</a>`) {
			t.Errorf("output %q lacks the link to the requirement's page", out)
		}
	})
	t.Run("the requirement's name with markup, escaped", func(t *testing.T) {
		out := convert(t, tr, ad, "Model/req", "sysml-requirement::Model::'x<y'[]")
		if !strings.Contains(out, "<p>x&lt;y</p>") {
			t.Errorf("output %q does not escape the name", out)
		}
	})
}

// An unnamed requirement shows its text without a name paragraph (MC-26);
// a requirement with nothing to show drops the macro line (MC-12); a
// satisfy usage, a requirement that asserts satisfaction, shows its own
// details — which are none, so its page drops the line too.
func TestRequirementWithoutDetails(t *testing.T) {
	tr, ad := setupFixture(t, "requirements")
	t.Run("unnamed requirement", func(t *testing.T) {
		out := convert(t, tr, ad, "Model/unnamed-1", "sysml-requirement::[]")
		want := []string{"An unnamed shall not."}
		if got := paragraphs(out); !reflect.DeepEqual(got, want) {
			t.Errorf("paragraphs = %q\nwant %q", got, want)
		}
	})
	t.Run("requirement with nothing to show", func(t *testing.T) {
		out := convert(t, tr, ad, "Model/unnamed-2", "sysml-requirement::[]")
		if out != "" {
			t.Errorf("output %q, want nothing: the macro line is dropped", out)
		}
	})
	t.Run("a satisfy usage shows no details", func(t *testing.T) {
		out := convert(t, tr, ad, "Model/unnamed-3", "sysml-requirement::[]")
		if out != "" {
			t.Errorf("output %q, want nothing: the macro line is dropped", out)
		}
	})
}

// A target that is not a requirement, and one naming no element, fail the
// macro (MC-19): a placeholder in the macro's place and one warning.
func TestRequirementFailures(t *testing.T) {
	tr, ad := setupFixture(t, "requirements")
	page := Attributes(pageAt(t, tr, "Model/req").ID)
	mustFail(t, ad, "sysml-requirement::a[]", page,
		`Model::req: sysml-requirement::a[]: Model::a is a PartUsage, not a requirement; name a requirement`)
	mustFail(t, ad, "sysml-requirement::Nothing[]", page,
		`Model::req: sysml-requirement::Nothing[]: the model has no element named "Nothing"`)
	mustFail(t, ad, "sysml-requirement::a[text=false]", page,
		`Model::req: sysml-requirement::a[text=false]: Model::a is a PartUsage, not a requirement; name a requirement`)
}

// The five boolean attributes show or hide their sections: shown when
// absent or set bare, hidden by false, off or no.
func TestAttrShown(t *testing.T) {
	cases := []struct {
		name  string
		attrs map[string]any
		want  bool
	}{
		{"absent", nil, true},
		{"set bare", map[string]any{"text": nil}, true},
		{"true", map[string]any{"text": true}, true},
		{"false", map[string]any{"text": false}, false},
		{"the string false", map[string]any{"text": "false"}, false},
		{"off", map[string]any{"text": "off"}, false},
		{"no", map[string]any{"text": "no"}, false},
		{"a name in another case", map[string]any{"text": "FALSE"}, false},
		{"another attribute set does not affect this one", map[string]any{"derived": "off"}, true},
	}
	for _, c := range cases {
		t.Run(c.name, func(t *testing.T) {
			attrs := c.attrs
			if attrs == nil {
				attrs = map[string]any{}
			}
			if got := attrShown(attrs, "text"); got != c.want {
				t.Errorf("attrShown = %v, want %v", got, c.want)
			}
		})
	}
}

// The attributes written on a failed call are in the macro as the warning
// and the placeholder name it, in call order.
func TestReqWritten(t *testing.T) {
	if got := reqWritten("sysml-requirement", "::", "a", map[string]any{"derived": "off", "text": false}); got != "sysml-requirement::a[text=false,derived=off]" {
		t.Errorf("reqWritten = %q", got)
	}
	if got := reqWritten("sysml-requirement", "::", "a", nil); got != "sysml-requirement::a[]" {
		t.Errorf("reqWritten = %q", got)
	}
}
