// Copyright 2026 Petr Mukhachev
// SPDX-License-Identifier: MIT

package macros

import (
	"reflect"
	"strings"
	"testing"
)

// The macro on the page's requirement (MC-30). The // notes in
// testdata/requirements state the expectations.
func TestSatisfiedBy(t *testing.T) {
	tr, ad := setupFixture(t, "requirements")
	t.Run("explicit and implicit subject", func(t *testing.T) {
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
	t.Run("a requirement with no relationships drops the line", func(t *testing.T) {
		out := convert(t, tr, ad, "Model/unnamed-2", "sysml-satisfied-by::[]")
		if out != "" {
			t.Errorf("output %q, want nothing: the macro line is dropped", out)
		}
	})
}
