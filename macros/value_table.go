// Copyright 2026 Petr Mukhachev
// SPDX-License-Identifier: MIT

package macros

import (
	"fmt"
	"html"
	"strings"

	"github.com/Open-MBEE/OpenSysML/client/opensysml"
	asciidoctor "github.com/rolling-robot/asciidoctorg"
	"github.com/rolling-robot/sysml-publisher/sysml"
)

// ValueTable is the block macro sysml-value-table::[<element>][], replaced
// by a table of the attributes of the element the target names (MC-34): its
// own attributes first, then those it inherits through its general types,
// one row each, the value evaluated with the element as subject and shown as
// sysml-value shows it (MC-14). The filter attribute is an element-filter
// expression judged per row, as sysml-member-list's is (MC-12).
const ValueTable = "sysml-value-table"

// ValueTableRole is the role of the table, for styling.
const ValueTableRole = "sysml-value-table"

func registerValueTable(g *asciidoctor.ExtensionGroup, e *env) {
	block(g, e, ValueTable, &asciidoctor.MacroOptions{PositionalAttributes: []string{"filter"}}, valueTableWritten,
		func(c call[asciidoctor.StructuralNode]) (asciidoctor.StructuralNode, error) {
			n := c.element
			if c.target != "" {
				id, err := valueTableElement(c.target, n, e)
				if err != nil {
					return nil, err
				}
				n.id = id
			}
			attrs, err := e.md.attributes(n.id)
			if err != nil {
				return nil, err
			}
			var judge *filterJudge
			if expr := memberFilter(c.attrs); expr != "" {
				judge = e.newFilterJudge(expr, "table row", "table rows")
				var kept []sysml.Ref
				for _, a := range attrs {
					ok, err := judge.admits(a.ID)
					if err != nil {
						return nil, err
					}
					if ok {
						kept = append(kept, a)
					}
				}
				attrs = kept
			}
			if len(attrs) == 0 {
				return nil, nil // nothing to show; the macro line is dropped
			}
			tbl, reasons, err := e.valueTable(c.parent, c.page.id, n, attrs)
			if err != nil {
				return nil, err
			}
			if msg := judge.warning(); msg != "" {
				reasons = append(reasons, msg)
			}
			if len(reasons) > 0 {
				e.warn(Warning{Page: c.page.qualifiedName, Macro: c.macro, Message: strings.Join(reasons, "; ")})
			}
			return tbl, nil
		})
}

// valueTableElement is the element whose attributes sysml-value-table
// shows: the target names an element (MC-15). A kind name is no target.
func valueTableElement(target string, n element, e *env) (string, error) {
	return targetElement(target, n, e, func(string) string {
		return "a value table lists an element's attributes, not a kind"
	})
}

// valueTable is the table of attrs, the attributes of subject: each row is
// the attribute's name, linked from the page of element from (MC-18) when it
// has one, and its value. reasons are what the table could not show as the
// value itself: a composite value, or a value that could not be evaluated.
func (e *env) valueTable(parent asciidoctor.StructuralNode, from string, subject element, attrs []sysml.Ref) (*asciidoctor.Table, []string, error) {
	tbl, err := asciidoctor.CreateTable(parent, nil)
	if err != nil {
		return nil, nil, err
	}
	var cols [2]*asciidoctor.Column
	for i := range cols {
		if cols[i], err = asciidoctor.CreateTableColumn(tbl, i, nil); err != nil {
			return nil, nil, err
		}
		tbl.AddColumn(cols[i])
	}
	row := func(section asciidoctor.TableSection, name, value string) error {
		c1, err := asciidoctor.CreateTableCell(cols[0], name, nil)
		if err != nil {
			return err
		}
		c2, err := asciidoctor.CreateTableCell(cols[1], value, nil)
		if err != nil {
			return err
		}
		tbl.AddRow(section, c1, c2)
		return nil
	}
	if err := row(asciidoctor.TableHeader, "Attribute", "Value"); err != nil {
		return nil, nil, err
	}
	var reasons []string
	for _, a := range attrs {
		name, err := e.names.name(a.ID)
		if err != nil {
			return nil, nil, err
		}
		text, noValue, warning := NoValue, true, ""
		if name != sysml.UnnamedName {
			// The subject by element id, which the service reads when it is
			// no qualified name (§13, 6) — no name to construct or resolve.
			v, verr := e.m.Evaluate(e.ctx, subject.id, quoteName(name))
			text, noValue, warning = valueCell(name, v, verr)
		}
		if warning != "" {
			reasons = append(reasons, warning)
		}
		cell := html.EscapeString(text)
		if noValue {
			cell = `<span class="no-value">` + cell + `</span>`
		}
		label := html.EscapeString(name)
		if name != sysml.UnnamedName {
			if label, err = e.linkTo(parent, from, a.ID, label); err != nil {
				return nil, nil, err
			}
		}
		if err := row(asciidoctor.TableBody, passthrough(label), passthrough(cell)); err != nil {
			return nil, nil, err
		}
	}
	tbl.AddRole(ValueTableRole)
	tbl.AssignColumnWidths()
	return tbl, reasons, nil
}

// valueCell is how a table row shows an evaluated value: its text, or NoValue
// when it has none or cannot be evaluated, or CompositeText when it is
// composite. noValue says the cell is the no-value marker (it is styled as
// one); warning says why the cell is not the value itself, "" when it is.
func valueCell(name string, v opensysml.Value, err error) (text string, noValue bool, warning string) {
	if err != nil {
		return NoValue, true, fmt.Sprintf("%s could not be evaluated; shown as %s: %v", name, NoValue, err)
	}
	text, kind := formatValue(v)
	switch kind {
	case valueComposite:
		return CompositeText, false, fmt.Sprintf("%s is composite; shown as %s", name, CompositeText)
	case valueNone:
		return NoValue, true, ""
	default:
		return text, false, ""
	}
}

// valueTableWritten is the written form of sysml-value-table: the macro as
// written, the filter attribute when given, [] otherwise.
func valueTableWritten(name, sep, target string, attrs map[string]any) string {
	attrsText := "[]"
	if f := memberFilter(attrs); f != "" {
		attrsText = "[filter=" + f + "]"
	}
	return name + sep + target + attrsText
}
