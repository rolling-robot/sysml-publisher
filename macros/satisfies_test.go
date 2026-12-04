// Copyright 2026 Petr Mukhachev
// SPDX-License-Identifier: MIT

package macros

import (
	"reflect"
	"strings"
	"testing"
)

// The macro on the page's element and by target, with the doc attribute
// (MC-32). The // notes in testdata/requirements state the expectations.
func TestSatisfies(t *testing.T) {
	tr, ad := setupFixture(t, "requirements")
	t.Run("the satisfier named in the by, on its page, with the doc", func(t *testing.T) {
		out := convert(t, tr, ad, "Model/a", "sysml-satisfies::[]")
		want := []string{"req: The system shall do X."}
		if got := paragraphs(out); !reflect.DeepEqual(got, want) {
			t.Errorf("paragraphs = %q\nwant %q", got, want)
		}
		// The requirements link to their pages (MC-18); the doc after the
		// name is plain text.
		if !strings.Contains(out, `<a href="../req/index.html">req</a>: The system shall do X.`) {
			t.Errorf("output %q lacks the link followed by the doc", out)
		}
	})
	t.Run("doc=false leaves the name alone", func(t *testing.T) {
		out := convert(t, tr, ad, "Model/a", "sysml-satisfies::[doc=false]")
		want := []string{"req"}
		if got := paragraphs(out); !reflect.DeepEqual(got, want) {
			t.Errorf("paragraphs = %q\nwant %q", got, want)
		}
	})
	t.Run("the positional false is a rep language now, so the doc stays", func(t *testing.T) {
		out := convert(t, tr, ad, "Model/a", "sysml-satisfies::[false]")
		want := []string{"req: The system shall do X."}
		if got := paragraphs(out); !reflect.DeepEqual(got, want) {
			t.Errorf("paragraphs = %q\nwant %q", got, want)
		}
		// rep is the first positional attribute: [false] names the
		// language "false", which no requirement has, so every item falls
		// back to its default text, documentation shown (MC-33).
		wantWarnings(t, ad, `Model::a: sysml-satisfies::[rep=false]: no list item has a representation in language "false"`)
	})
	t.Run("the owner of a satisfy without a by, by target", func(t *testing.T) {
		out := convert(t, tr, ad, "Model/req", "sysml-satisfies::probe[]")
		want := []string{"req: The system shall do X."}
		if got := paragraphs(out); !reflect.DeepEqual(got, want) {
			t.Errorf("paragraphs = %q\nwant %q", got, want)
		}
		// req is the page's own element: shown as text, not linked (MC-18).
		if strings.Contains(out, `<a href="../req/index.html">`) {
			t.Errorf("output %q links the page's own element", out)
		}
	})
	t.Run("an element satisfying nothing drops the line", func(t *testing.T) {
		out := convert(t, tr, ad, "Model/a", "sysml-satisfies::req2[]")
		if out != "" {
			t.Errorf("output %q, want nothing: the macro line is dropped", out)
		}
	})
	t.Run("a doc value that is neither true nor false fails", func(t *testing.T) {
		page := Attributes(pageAt(t, tr, "Model/req").ID)
		mustFail(t, ad, "sysml-satisfies::a[doc=maybe]", page,
			`Model::req: sysml-satisfies::a[doc=maybe]: doc "maybe" is not true or false`)
	})
}
