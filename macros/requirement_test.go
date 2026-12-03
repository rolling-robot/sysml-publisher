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
// stripped, in order: a list macro's items read as their texts.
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

// The four list macros on the page's requirement (MC-28..MC-31). The //
// notes in testdata/requirements state the expectations.
func TestRequirementMacros(t *testing.T) {
	tr, ad := setupFixture(t, "requirements")
	t.Run("an assumption's name with markup, escaped", func(t *testing.T) {
		out := convert(t, tr, ad, "Model/req", "sysml-derived-from::Model::req2[]")
		// req2 derives from 'derived' and from 'x<y', whose name has
		// markup characters; the list escapes it.
		if !strings.Contains(out, "<p>x&lt;y</p>") {
			t.Errorf("output %q does not escape the name", out)
		}
		if !strings.Contains(out, `<a href="../derived/index.html">derived</a>`) {
			t.Errorf("output %q lacks the link to derived's page", out)
		}
	})
	t.Run("satisfied by, explicit and implicit subject", func(t *testing.T) {
		out := convert(t, tr, ad, "Model/req", "sysml-satisfied-by::[]")
		want := []string{"a", "probe"}
		if got := paragraphs(out); !reflect.DeepEqual(got, want) {
			t.Errorf("paragraphs = %q\nwant %q", got, want)
		}
		// The satisfying parts link to their pages (MC-18).
		for _, href := range []string{`<a href="../a/index.html">a</a>`, `<a href="../probe/index.html">probe</a>`} {
			if !strings.Contains(out, href) {
				t.Errorf("output %q lacks the link %q", out, href)
			}
		}
	})
	t.Run("assumptions, the named one alone", func(t *testing.T) {
		// The unnamed assumption has no readable documentation (AGENTS.md
		// §13, 17), so it shows nothing; the required constraint is no
		// assumption.
		out := convert(t, tr, ad, "Model/req", "sysml-assumptions::[]")
		want := []string{"c2"}
		if got := paragraphs(out); !reflect.DeepEqual(got, want) {
			t.Errorf("paragraphs = %q\nwant %q", got, want)
		}
		if !strings.Contains(out, `class="ulist sysml-assumptions"`) {
			t.Errorf("output %q is not a sysml-assumptions ulist", out)
		}
	})
	t.Run("nothing to derive from drops the line", func(t *testing.T) {
		out := convert(t, tr, ad, "Model/req", "sysml-derived-from::[]")
		if out != "" {
			t.Errorf("output %q, want nothing: the macro line is dropped", out)
		}
	})
}

// The lists link to the other requirements' pages (MC-18), by any naming.
func TestRequirementMacrosTargets(t *testing.T) {
	tr, ad := setupFixture(t, "requirements")
	t.Run("the requirement derived from another, on its page", func(t *testing.T) {
		out := convert(t, tr, ad, "Model/derived", "sysml-derived-from::[]")
		want := []string{"req"}
		if got := paragraphs(out); !reflect.DeepEqual(got, want) {
			t.Errorf("paragraphs = %q\nwant %q", got, want)
		}
	})
	t.Run("the requirements derived from it, by quoted name from another page", func(t *testing.T) {
		out := convert(t, tr, ad, "Model/req2", "sysml-derives::'derived'[]")
		want := []string{"req2"}
		if got := paragraphs(out); !reflect.DeepEqual(got, want) {
			t.Errorf("paragraphs = %q\nwant %q", got, want)
		}
		// The page's own element is not linked (MC-18).
		if strings.Contains(out, `<a href="../req2/index.html">req2</a>`) {
			t.Errorf("output %q links to its own page", out)
		}
	})
	t.Run("the other requirement's page is linked", func(t *testing.T) {
		out := convert(t, tr, ad, "Model/req2", "sysml-derived-from::[]")
		if !strings.Contains(out, `<a href="../derived/index.html">derived</a>`) {
			t.Errorf("output %q lacks the link to the requirement's page", out)
		}
	})
}

// Empty lists drop the macro line (MC-12); a satisfy usage, a requirement
// that asserts satisfaction, has no relationships of its own.
func TestRequirementMacrosEmpty(t *testing.T) {
	tr, ad := setupFixture(t, "requirements")
	cases := []struct{ name, dir, src string }{
		{"a requirement with no relationships", "Model/unnamed-2", "sysml-satisfied-by::[]"},
		{"a satisfy usage", "Model/unnamed-3", "sysml-derived-from::[]"},
		{"nothing derives from req2", "Model/req2", "sysml-derives::[]"},
		{"no assumptions", "Model/req2", "sysml-assumptions::[]"},
		{"an unnamed requirement with no assumptions", "Model/unnamed-1", "sysml-assumptions::[]"},
	}
	for _, c := range cases {
		t.Run(c.name, func(t *testing.T) {
			out := convert(t, tr, ad, c.dir, c.src)
			if out != "" {
				t.Errorf("output %q, want nothing: the macro line is dropped", out)
			}
		})
	}
}

// A target that is not a requirement, and one naming no element, fail the
// macro (MC-19): a placeholder in the macro's place and one warning.
func TestRequirementMacrosFailures(t *testing.T) {
	tr, ad := setupFixture(t, "requirements")
	page := Attributes(pageAt(t, tr, "Model/req").ID)
	for _, name := range []string{"sysml-derived-from", "sysml-derives", "sysml-satisfied-by", "sysml-assumptions"} {
		mustFail(t, ad, name+"::a[]", page,
			`Model::req: `+name+`::a[]: Model::a is a PartUsage, not a requirement; name a requirement`)
		mustFail(t, ad, name+"::Nothing[]", page,
			`Model::req: `+name+`::Nothing[]: the model has no element named "Nothing"`)
	}
}
