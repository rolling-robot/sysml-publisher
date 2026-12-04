// Copyright 2026 Petr Mukhachev
// SPDX-License-Identifier: MIT

package macros

import (
	"fmt"
	"regexp"
	"slices"
	"strings"
	"testing"

	asciidoctor "github.com/rolling-robot/asciidoctorg"
)

var itemRx = regexp.MustCompile(`<li>\s*<p>(.*?)</p>`)

// The expectations are the // notes in testdata/members-list/members-list.sysml.
func TestMembersList(t *testing.T) {
	tr, ad := setupFixture(t, "members-list")
	cases := []struct {
		name, page, macro string
		want              []string // list items as HTML; nil: no list
		warn              string   // a warning the conversion reports, checked as a substring (the service's error text is not pinned)
	}{
		{"all members with types", "M/pd", "sysml-members-list::[]", []string{
			"mass (Real)",
			"a*b*&#43;&#43;&#43;c (Port)",
			`<a href="sub/index.html">sub</a> (Part)`,
			"Unnamed (other)",
			"wheels (Wheel)",
			"front (Wheel)",
			"spare (Sport)",
			"Racing",
			"both (Sport)",
			"link (BinaryInterface)",
		}, ""},
		// The filter is an element-filter expression, judged per member as
		// expose judges one: `@T` is the conformance `@T` states, so an
		// interface usage conforms to PartUsage.
		{"kind by classification", "M/pd", `sysml-members-list::[filter="@SysML::PartUsage"]`,
			[]string{`<a href="sub/index.html">sub</a>`, "Unnamed", "wheels", "front", "spare", "both", "link"}, ""},
		{"definition kind", "M/pd", `sysml-members-list::[filter="@SysML::PartDefinition"]`, []string{"Racing"}, ""},
		{"attribute kind", "M/pd", `sysml-members-list::[filter="@SysML::AttributeUsage"]`, []string{"mass"}, ""},
		{"abstract metaclass: every usage", "M/pd", `sysml-members-list::[filter="@SysML::Usage"]`,
			[]string{"mass", "a*b*&#43;&#43;&#43;c", `<a href="sub/index.html">sub</a>`, "Unnamed", "wheels", "front", "spare", "both", "link"}, ""},
		{"metadata classification", "M/pd", `sysml-members-list::[filter="@M::graded"]`,
			[]string{"front", "spare", "both"}, ""},
		{"metadata nobody carries", "M/pd", `sysml-members-list::[filter="@M::tag"]`, nil, ""},
		{"target names the element", "M/leaf", `sysml-members-list::pd[filter="@SysML::AttributeUsage"]`, []string{"mass"}, ""},
		{"filter and rep, the second positional", "M/pd", `sysml-members-list::[adoc, @SysML::AttributeUsage]`, []string{"mass"},
			"no list item has a representation in language \"adoc\""},
		// A feature comparison is judged by the service's expression
		// evaluator, which reads the metadata def's default, not the
		// candidate's annotation binding (AGENTS §13): the bound 3 of spare
		// is not seen, every member answers 2 > 2 = false, and the list is
		// empty. The real filter keeps spare. This pins what the service
		// answers today; it changes when upstream can read the binding.
		{"feature comparison reads the default (the gap)", "M/pd",
			`sysml-members-list::[filter="@M::graded and M::graded::least > 2"]`, nil, ""},
		{"an expression that cannot be judged keeps every member", "M/pd", `sysml-members-list::[filter="@M::nothing"]`,
			[]string{"mass", "a*b*&#43;&#43;&#43;c", `<a href="sub/index.html">sub</a>`, "Unnamed", "wheels", "front", "spare", "Racing", "both", "link"},
			"the filter could not judge any list item: opensysml: Evaluate: evaluation failed: filter condition cannot be evaluated"},
		{"a non-boolean answer keeps every member", "M/pd", `sysml-members-list::[filter="1 + 2"]`,
			[]string{"mass", "a*b*&#43;&#43;&#43;c", `<a href="sub/index.html">sub</a>`, "Unnamed", "wheels", "front", "spare", "Racing", "both", "link"},
			"the filter is not boolean-valued: it answers 3"},
		{"the page's element's members only", "M/leaf", "sysml-members-list::[]", []string{"q (Port)"}, ""},
		{"no members", "M/pd/sub", "sysml-members-list::[]", nil, ""},
	}
	for _, c := range cases {
		t.Run(c.name, func(t *testing.T) {
			out, err := ad.Convert(c.macro+"\n\nAfter.", &asciidoctor.Options{Attributes: Attributes(pageAt(t, tr, c.page).ID)})
			if err != nil {
				t.Fatal(err)
			}
			if !strings.Contains(out, "<p>After.</p>") {
				t.Errorf("the text after the macro is lost: %q", out)
			}
			var got []string
			for _, m := range itemRx.FindAllStringSubmatch(out, -1) {
				got = append(got, m[1])
			}
			if !slices.Equal(got, c.want) {
				t.Errorf("items:\n got %q\nwant %q", got, c.want)
			}
			hasList := strings.Contains(out, `<div class="ulist sysml-members-list">`)
			if hasList != (c.want != nil) {
				t.Errorf("list with role sysml-members-list present = %v, want %v: %q", hasList, c.want != nil, out)
			}
			if c.warn != "" {
				ws := lastWarnings(t, ad)
				found := false
				for _, w := range ws {
					if strings.Contains(w, c.warn) {
						found = true
					}
				}
				if !found {
					t.Errorf("no warning containing %q in %q", c.warn, ws)
				}
			} else if ws := lastWarnings(t, ad); len(ws) > 0 {
				t.Errorf("unexpected warnings %q", ws)
			}
		})
	}
}

func TestMembersListErrors(t *testing.T) {
	tr, ad := setupFixture(t, "members-list")
	page := Attributes(pageAt(t, tr, "M/pd").ID)
	cases := []struct{ name, macro, want string }{
		{"unknown element", "sysml-members-list::Nothing[]",
			`M::pd: sysml-members-list::Nothing[]: the model has no element named "Nothing"`},
		{"a kind name is no target", "sysml-members-list::partUsage[]",
			`M::pd: sysml-members-list::partUsage[]: the model has no element named "partUsage"; partUsage is an element kind; to select the members of a kind, write filter="@SysML::PartUsage"`},
		{"ambiguous plain name", "sysml-members-list::x[]",
			`M::pd: sysml-members-list::x[]: "x" names several elements (M::A::x, M::B::x); use a qualified name`},
	}
	for _, c := range cases {
		t.Run(c.name, func(t *testing.T) {
			mustFail(t, ad, c.macro, page, c.want)
		})
	}
}

// The members a list is made of: owned members without annotations and
// multiplicities, each with its metaclass and its types, those a usage
// gets through subsetting or redefinition included (MC-12).
func TestMembers(t *testing.T) {
	tr, _ := setupFixture(t, "members-list")
	e := newEnv(t.Context(), tr.Model.Model, tr, nil)
	ms, err := members(e, pageAt(t, tr, "M/pd").ID)
	if err != nil {
		t.Fatal(err)
	}
	var got []string
	for _, m := range ms {
		got = append(got, fmt.Sprintf("%s %s %v", m.name, m.metaclass, m.types))
	}
	want := []string{
		"mass AttributeUsage [Real]",
		"a*b*+++c PortUsage [Port]",
		"sub PartUsage [Part]",
		"Unnamed PartUsage [other]",
		"wheels PartUsage [Wheel]",
		"front PartUsage [Wheel]",
		"spare PartUsage [Sport]",
		"Racing PartDefinition []",
		"both PartUsage [Sport]",
		"link InterfaceUsage [BinaryInterface]",
	}
	if !slices.Equal(got, want) {
		t.Errorf("members:\n got %q\nwant %q", got, want)
	}
}
