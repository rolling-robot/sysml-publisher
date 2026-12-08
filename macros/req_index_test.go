// Copyright 2026 Petr Mukhachev
// SPDX-License-Identifier: MIT

package macros

import (
	"html"
	"regexp"
	"strings"
	"testing"

	asciidoctor "github.com/rolling-robot/asciidoctorg"
	"github.com/rolling-robot/sysml-publisher/internal/tree"
)

// pTexts is a conversion's paragraphs and list items as plain text, tags
// stripped, in order: a list macro's items read as their texts. A rep item
// without a title has an empty {empty} line before its attached blocks
// (MC-33), which is no text and is left out.
var pTexts = regexp.MustCompile(`<p>(.*?)</p>`)

func paragraphs(out string) []string {
	var got []string
	for _, m := range pTexts.FindAllStringSubmatch(out, -1) {
		text := regexp.MustCompile(`<[^>]*>`).ReplaceAllString(m[1], "")
		text = html.UnescapeString(strings.TrimSpace(text))
		if text == "" {
			continue
		}
		got = append(got, text)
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

// A target that is not a requirement, and one naming no element, fail every
// requirement macro (MC-19): a placeholder in the macro's place and one
// warning. The target machinery is the macros' shared part.
func TestRequirementMacrosFailures(t *testing.T) {
	tr, ad := setupFixture(t, "requirements")
	page := Attributes(pageAt(t, tr, "Model/req").ID)
	for _, name := range []string{"sysml-derived-from", "sysml-derives", "sysml-satisfied-by", "sysml-assumptions"} {
		mustFail(t, ad, name+"::a[]", page,
			`Model::req: `+name+`::a[]: Model::a is a PartUsage, not a requirement; name a requirement`)
		mustFail(t, ad, name+"::Nothing[]", page,
			`Model::req: `+name+`::Nothing[]: the model has no element named "Nothing"`)
	}
	// sysml-satisfies takes any element as target, so only the unknown
	// name fails it.
	mustFail(t, ad, "sysml-satisfies::Nothing[]", page,
		`Model::req: sysml-satisfies::Nothing[]: the model has no element named "Nothing"`)
}
