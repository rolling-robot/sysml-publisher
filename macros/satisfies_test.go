// Copyright 2026 Petr Mukhachev
// SPDX-License-Identifier: MIT

package macros

import (
	"reflect"
	"strings"
	"testing"
)

// The macro on the page's element and by target (MC-32). The // notes in
// testdata/requirements state the expectations.
func TestSatisfies(t *testing.T) {
	tr, ad := setupFixture(t, "requirements")
	t.Run("the satisfier named in the by, on its page", func(t *testing.T) {
		out := convert(t, tr, ad, "Model/a", "sysml-satisfies::[]")
		want := []string{"req"}
		if got := paragraphs(out); !reflect.DeepEqual(got, want) {
			t.Errorf("paragraphs = %q\nwant %q", got, want)
		}
		// The requirements link to their pages (MC-18).
		if !strings.Contains(out, `<a href="../req/index.html">req</a>`) {
			t.Errorf("output %q lacks the link to req's page", out)
		}
	})
	t.Run("the owner of a satisfy without a by, by target", func(t *testing.T) {
		out := convert(t, tr, ad, "Model/req", "sysml-satisfies::probe[]")
		want := []string{"req"}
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
}
