// Copyright 2026 Petr Mukhachev
// SPDX-License-Identifier: MIT

package macros

import (
	"reflect"
	"strings"
	"testing"
)

// The macro on the page's requirement (MC-31). The // notes in
// testdata/requirements state the expectations.
func TestAssumptions(t *testing.T) {
	tr, ad := setupFixture(t, "requirements")
	t.Run("the named one alone", func(t *testing.T) {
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
	t.Run("no assumptions drops the line", func(t *testing.T) {
		out := convert(t, tr, ad, "Model/req2", "sysml-assumptions::[]")
		if out != "" {
			t.Errorf("output %q, want nothing: the macro line is dropped", out)
		}
	})
	t.Run("an unnamed requirement with no assumptions", func(t *testing.T) {
		out := convert(t, tr, ad, "Model/unnamed-1", "sysml-assumptions::[]")
		if out != "" {
			t.Errorf("output %q, want nothing: the macro line is dropped", out)
		}
	})
}
