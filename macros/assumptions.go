// Copyright 2026 Petr Mukhachev
// SPDX-License-Identifier: MIT

package macros

import (
	"html"
	"strings"

	asciidoctor "github.com/rolling-robot/asciidoctorg"
)

// Assumptions is the block macro sysml-assumptions::[<element>][], replaced
// by a bullet list of the element's assumption constraints, each as its
// name, a colon and its documentation as escaped plain text, the name alone
// when it has no readable documentation (MC-31; OpenSysML exports no docs
// of assume/require constraint members yet, AGENTS.md §13, 17).
const Assumptions = "sysml-assumptions"

// AssumptionsRole is the role of the list, for styling.
const AssumptionsRole = "sysml-assumptions"

func registerAssumptions(g *asciidoctor.ExtensionGroup, e *env) {
	block(g, e, Assumptions, &asciidoctor.MacroOptions{PositionalAttributes: []string{"rep"}}, repWritten,
		func(c call[asciidoctor.StructuralNode]) (asciidoctor.StructuralNode, error) {
			id, err := reqTarget(c, e)
			if err != nil {
				return nil, err
			}
			assumed, err := e.m.Props(e.ctx, id, "assumedConstraint")
			if err != nil {
				return nil, err
			}
			rep := repOf(c.attrs)
			// item carries what a list item needs: the assumption, the
			// text and whether the text came from a representation (MC-33).
			type item struct {
				id, text string
				fromRep  bool
			}
			var items []item
			for _, a := range assumed.Refs("assumedConstraint") {
				def, err := e.assumptionText(a.ID)
				if err != nil {
					return nil, err
				}
				var text string
				fromRep := false
				if rep.enabled() {
					if text, err = rep.text(e, a.ID); err != nil {
						return nil, err
					}
					if text != "" {
						fromRep = true
					} else {
						rep.missed()
					}
				}
				if text == "" {
					if def == "" {
						continue // nothing at all: not listed, and not missed
					}
					text = passthrough(def)
				}
				items = append(items, item{a.ID, text, fromRep})
			}
			if len(items) == 0 {
				return nil, nil // nothing to list; the macro line is dropped
			}
			list, err := asciidoctor.CreateList(c.parent, "ulist", asciidoctor.Attributes{"role": AssumptionsRole})
			if err != nil {
				return nil, err
			}
			for _, it := range items {
				li, err := addItem(list, it.id, it.text, it.fromRep)
				if err != nil {
					return nil, err
				}
				list.AddItem(li)
			}
			if msg := rep.warning(); msg != "" {
				e.warn(Warning{Page: c.page.qualifiedName, Macro: c.macro, Message: msg})
			}
			return list, nil
		})
}

// assumptionText is one assumption constraint's text: its name, a colon and
// the doc bodies, escaped plain text, when it has a name; the docs alone
// when it has none; "" when it has neither.
func (e *env) assumptionText(id string) (string, error) {
	name, err := e.m.Name(e.ctx, id)
	if err != nil {
		return "", err
	}
	docs, err := e.m.Docs(e.ctx, id)
	if err != nil {
		return "", err
	}
	if name == "" && len(docs) == 0 {
		return "", nil
	}
	var parts []string
	if name != "" {
		parts = append(parts, html.EscapeString(name))
	}
	for _, d := range docs {
		parts = append(parts, html.EscapeString(d))
	}
	if len(parts) == 1 {
		return parts[0], nil
	}
	return parts[0] + ": " + strings.Join(parts[1:], " "), nil
}
