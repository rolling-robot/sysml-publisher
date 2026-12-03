// Copyright 2026 Petr Mukhachev
// SPDX-License-Identifier: MIT

package macros

import (
	"reflect"
	"strings"
	"testing"
)

// The macro on the page's requirement and by target (MC-28). The // notes
// in testdata/requirements state the expectations.
func TestDerivedFrom(t *testing.T) {
	tr, ad := setupFixture(t, "requirements")
	t.Run("an escaped name in the list", func(t *testing.T) {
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
	t.Run("the requirement derived from another, on its page", func(t *testing.T) {
		out := convert(t, tr, ad, "Model/derived", "sysml-derived-from::[]")
		want := []string{"req"}
		if got := paragraphs(out); !reflect.DeepEqual(got, want) {
			t.Errorf("paragraphs = %q\nwant %q", got, want)
		}
	})
	t.Run("nothing to derive from drops the line", func(t *testing.T) {
		out := convert(t, tr, ad, "Model/req", "sysml-derived-from::[]")
		if out != "" {
			t.Errorf("output %q, want nothing: the macro line is dropped", out)
		}
	})
	t.Run("a satisfy usage is no requirement to derive from", func(t *testing.T) {
		out := convert(t, tr, ad, "Model/unnamed-3", "sysml-derived-from::[]")
		if out != "" {
			t.Errorf("output %q, want nothing: the macro line is dropped", out)
		}
	})
}
