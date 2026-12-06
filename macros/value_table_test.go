// Copyright 2026 Petr Mukhachev
// SPDX-License-Identifier: MIT

package macros

import (
	"regexp"
	"strings"
	"testing"

	asciidoctor "github.com/rolling-robot/asciidoctorg"
)

var (
	valueHeaderRx = regexp.MustCompile(`<th [^>]*>(.*?)</th>`)
	valueCellRx   = regexp.MustCompile(`<td [^>]*><p class="tableblock">(.*?)</p></td>`)
	valueTableRx  = regexp.MustCompile(`(?s)<table[^>]*sysml-value-table.*?</table>`)
)

// valueRows reads the value table of out as "attribute = value" rows, the
// header row left out; ok is false when the macro line was dropped.
func valueRows(t *testing.T, out string) (rows []string, ok bool) {
	t.Helper()
	table := valueTableRx.FindString(out)
	if table == "" {
		return nil, false
	}
	head := valueHeaderRx.FindAllStringSubmatch(table, -1)
	if len(head) != 2 || head[0][1] != "Attribute" || head[1][1] != "Value" {
		t.Fatalf("table without the Attribute/Value header: %q", table)
	}
	cells := valueCellRx.FindAllStringSubmatch(table, -1)
	for i := 0; i+1 < len(cells); i += 2 {
		rows = append(rows, cells[i][1]+" = "+cells[i+1][1])
	}
	return rows, true
}

// The expectations are the // notes in testdata/value-table/value-table.sysml.
func TestValueTable(t *testing.T) {
	tr, ad := setupFixture(t, "value-table")
	var (
		baseRows = []string{
			"mass = 5 kg",
			"power = 0 W",
			`<a href="note/index.html">note</a> = base`,
		}
		// The same rows seen from Pump's page: the note link is relative to
		// Pump there.
		baseRowsFromPump = []string{
			"mass = 5 kg",
			"power = 0 W",
			`<a href="../Base/note/index.html">note</a> = base`,
		}
		pumpRows = []string{
			"mass = 7.5 kg",
			"flowRate = 2.5",
			"label = P-1",
			"ok = true",
			"level = Level::low",
			"size = [composite]",
			"caption = a&lt;b",
			"a*b*&#43;&#43;&#43;c = 1",
			"Unnamed = " + noValueHTML,
			"power = 0 W",
			`<a href="../Base/note/index.html">note</a> = base`,
		}
		customRows = []string{
			"mass = 8 kg",
			"flowRate = 2.5",
			"label = P-1",
			"ok = true",
			"level = Level::low",
			"size = [composite]",
			"caption = a&lt;b",
			"a*b*&#43;&#43;&#43;c = 1",
			"Unnamed = " + noValueHTML,
			"power = 0 W",
			`<a href="../Base/note/index.html">note</a> = base`,
		}
	)
	cases := []struct {
		name, page, src string
		want            []string // nil: the macro line is dropped
		warn            string   // a substring of the one warning; "": none
	}{
		// The element's own attributes first, then the inherited ones,
		// nearest first, a redefinition replacing the attribute it
		// redefines — transitively, so there is one mass row.
		{"own and inherited", "VT/Pump", "sysml-value-table::[]", pumpRows,
			"VT::Pump: sysml-value-table::[]: size is composite; shown as [composite]"},
		{"a usage redefines through the chain", "VT/custom", "sysml-value-table::[]", customRows,
			"VT::custom: sysml-value-table::[]: size is composite; shown as [composite]"},
		{"a base element", "VT/Base", "sysml-value-table::[]", baseRows, ""},
		// No attributes: the macro line is dropped, as an empty list is.
		{"no attributes", "VT/Empty", "sysml-value-table::[]", nil, ""},
		// An unnamed element is no expression subject, so its attribute
		// cannot be evaluated: the row shows (no value) and the table
		// reports why (AGENTS §13, 6).
		{"value not evaluated", "VT/unnamed-1", "sysml-value-table::[]",
			[]string{"weight = " + noValueHTML},
			"weight could not be evaluated; shown as (no value)"},
		// The filter is the element-filter expression of MC-12, judged per
		// row as expose judges one.
		{"filter, named", "VT/Pump", `sysml-value-table::[filter="@VT::graded"]`, []string{"flowRate = 2.5"}, ""},
		{"filter, first positional", "VT/Pump", "sysml-value-table::[@VT::graded]", []string{"flowRate = 2.5"}, ""},
		{"filter admits nothing", "VT/Pump", `sysml-value-table::[filter="@SysML::ReferenceUsage"]`, nil, ""},
		// An expression that cannot be judged keeps every row and warns
		// once; the composite row's warning is joined into the same one
		// (MC-7 keeps a warning once per page and macro).
		{"filter not judged", "VT/Pump", `sysml-value-table::[filter="@VT::nothing"]`, pumpRows,
			"size is composite; shown as [composite]; the filter could not judge any table row"},
		// The target names the element, from another page too.
		{"target names the element", "VT/Pump", "sysml-value-table::Base[]", baseRowsFromPump, ""},
		// On Base's page the table of Pump links its note from Base, so the
		// href is relative to Base.
		{"target by qualified name", "VT/Base", "sysml-value-table::VT::Pump[]",
			[]string{
				"mass = 7.5 kg", "flowRate = 2.5", "label = P-1", "ok = true",
				"level = Level::low", "size = [composite]", "caption = a&lt;b",
				"a*b*&#43;&#43;&#43;c = 1", "Unnamed = " + noValueHTML, "power = 0 W",
				`<a href="note/index.html">note</a> = base`,
			},
			"VT::Base: sysml-value-table::VT::Pump[]: size is composite; shown as [composite]"},
	}
	for _, c := range cases {
		t.Run(c.name, func(t *testing.T) {
			*recorded[ad] = nil
			out, err := ad.Convert(c.src, &asciidoctor.Options{Attributes: Attributes(pageAt(t, tr, c.page).ID)})
			if err != nil {
				t.Fatalf("conversion failed: %v", err)
			}
			got, ok := valueRows(t, out)
			if (c.want != nil) != ok {
				t.Errorf("table shown = %v, want %v", ok, c.want != nil)
			}
			if strings.Join(got, "\n") != strings.Join(c.want, "\n") {
				t.Errorf("rows:\n got %q\nwant %q", got, c.want)
			}
			ws := lastWarnings(t, ad)
			switch {
			case c.warn == "" && len(ws) != 0:
				t.Errorf("warnings %q, want none", ws)
			case c.warn != "" && len(ws) != 1:
				t.Errorf("warnings %q, want one", ws)
			case c.warn != "" && !strings.Contains(ws[0], c.warn):
				t.Errorf("warning\n got %q\nwant it to contain %q", ws[0], c.warn)
			}
		})
	}
}

// A missing, ambiguous or kind-name target fails the macro (MC-19): a
// placeholder and one warning, and nothing is listed.
func TestValueTableErrors(t *testing.T) {
	tr, ad := setupFixture(t, "value-table")
	page := Attributes(pageAt(t, tr, "VT/Pump").ID)
	cases := []struct{ name, src, want string }{
		{"unknown element", "sysml-value-table::Nothing[]",
			`VT::Pump: sysml-value-table::Nothing[]: the model has no element named "Nothing"`},
		{"ambiguous name", "sysml-value-table::x[]",
			`VT::Pump: sysml-value-table::x[]: "x" names several elements (VT::A::x, VT::B::x); use a qualified name`},
		{"kind name", "sysml-value-table::partUsage[]",
			`VT::Pump: sysml-value-table::partUsage[]: the model has no element named "partUsage"; partUsage is an element kind; a value table lists an element's attributes, not a kind`},
	}
	for _, c := range cases {
		t.Run(c.name, func(t *testing.T) {
			out := mustFail(t, ad, c.src, page, c.want)
			if valueTableRx.MatchString(out) {
				t.Errorf("output %q shows a table, want the placeholder alone", out)
			}
		})
	}
}

// The rows are the element's attributes through its general types, own
// first, nearest first, a redefinition folded transitively: custom's mass
// redefines Pump's, which redefines Base's.
func TestValueTableAttributes(t *testing.T) {
	tr, _ := setupFixture(t, "value-table")
	e := newEnv(t.Context(), tr.Model.Model, tr, nil)
	for _, c := range []struct {
		dir  string
		want []string
	}{
		{"VT/Pump", []string{"mass", "flowRate", "label", "ok", "level", "size", "caption", "a*b*+++c", "Unnamed", "power", "note"}},
		{"VT/custom", []string{"mass", "flowRate", "label", "ok", "level", "size", "caption", "a*b*+++c", "Unnamed", "power", "note"}},
		{"VT/Base", []string{"mass", "power", "note"}},
		{"VT/Empty", nil},
		{"VT/unnamed-1", []string{"weight"}},
	} {
		t.Run(c.dir, func(t *testing.T) {
			attrs, err := e.md.attributes(pageAt(t, tr, c.dir).ID)
			if err != nil {
				t.Fatal(err)
			}
			var got []string
			for _, a := range attrs {
				name, err := e.names.name(a.ID)
				if err != nil {
					t.Fatal(err)
				}
				got = append(got, name)
			}
			if strings.Join(got, ",") != strings.Join(c.want, ",") {
				t.Errorf("attributes:\n got %q\nwant %q", got, c.want)
			}
		})
	}
}
