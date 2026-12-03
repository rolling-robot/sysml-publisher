// Copyright 2026 Petr Mukhachev
// SPDX-License-Identifier: MIT

package macros

import (
	"reflect"
	"strings"
	"testing"
)

// The macro on the page's requirement and by target (MC-29).
func TestDerives(t *testing.T) {
	tr, ad := setupFixture(t, "requirements")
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
	t.Run("nothing derives from req2", func(t *testing.T) {
		out := convert(t, tr, ad, "Model/req2", "sysml-derives::[]")
		if out != "" {
			t.Errorf("output %q, want nothing: the macro line is dropped", out)
		}
	})
}
