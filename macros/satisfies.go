// Copyright 2026 Petr Mukhachev
// SPDX-License-Identifier: MIT

package macros

import (
	"fmt"
	"html"
	"strings"

	asciidoctor "github.com/rolling-robot/asciidoctorg"
)

// Satisfies is the block macro sysml-satisfies::[<element>][], the reverse
// of sysml-satisfied-by: a bullet list of the requirements the element
// satisfies — every satisfy usage whose satisfier (the feature written in
// its by) is the element, or, when the satisfy writes no by, whose owner it
// is (`satisfy req;` in a part asserts the part) (MC-32), each linked to
// its page (MC-18), followed by the requirement's documentation as escaped
// plain text, shown by default and left off by the doc=false attribute.
// Any element can satisfy, so the target — the page's element without one,
// else the element the target names (MC-15) — is not checked to be a
// requirement.
const Satisfies = "sysml-satisfies"

// SatisfiesRole is the role of the list, for styling.
const SatisfiesRole = "sysml-satisfies"

func registerSatisfies(g *asciidoctor.ExtensionGroup, e *env) {
	block(g, e, Satisfies,
		&asciidoctor.MacroOptions{PositionalAttributes: []string{"doc"}},
		func(name, sep, target string, attrs map[string]any) string {
			attrsText := "[]"
			if v, _ := attrs["doc"].(string); strings.TrimSpace(v) != "" {
				attrsText = "[doc=" + strings.TrimSpace(v) + "]"
			}
			return name + sep + target + attrsText
		},
		func(c call[asciidoctor.StructuralNode]) (asciidoctor.StructuralNode, error) {
			showDoc, err := parseSatisfiesDoc(c.attrs)
			if err != nil {
				return nil, err
			}
			id := c.page.id
			if c.target != "" {
				if id, err = nameTarget(c.target, c.page, e); err != nil {
					return nil, err
				}
			}
			idx, err := e.reqs()
			if err != nil {
				return nil, err
			}
			return satisfiesList(c, e, idx.satisfied(id), showDoc)
		})
}

// satisfiesList builds the ulist: one item per requirement, linked to its
// page when it has one and is not the page the macro is on (MC-18), with
// the requirement's documentation after the name when showDoc. No
// requirement, no list: the macro line is dropped (MC-12).
func satisfiesList(c call[asciidoctor.StructuralNode], e *env, ids []string, showDoc bool) (asciidoctor.StructuralNode, error) {
	if len(ids) == 0 {
		return nil, nil
	}
	list, err := asciidoctor.CreateList(c.parent, "ulist", asciidoctor.Attributes{"role": SatisfiesRole})
	if err != nil {
		return nil, err
	}
	for _, id := range ids {
		text, err := satisfiesItem(c, e, id, showDoc)
		if err != nil {
			return nil, err
		}
		li, err := asciidoctor.CreateListItem(list, passthrough(text))
		if err != nil {
			return nil, err
		}
		list.AddItem(li)
	}
	return list, nil
}

// satisfiesItem is one list item's text: the requirement's name, linked
// (MC-18), a colon and its doc bodies when showDoc; the docs alone when the
// requirement has no name; the name alone when it has no docs or the doc
// attribute said false.
func satisfiesItem(c call[asciidoctor.StructuralNode], e *env, id string, showDoc bool) (string, error) {
	name, err := e.names.name(id)
	if err != nil {
		return "", err
	}
	var text string
	if name != "" {
		if text, err = e.linkTo(c.parent, c.page.id, id, html.EscapeString(name)); err != nil {
			return "", err
		}
	}
	if !showDoc {
		return text, nil
	}
	docs, err := e.m.Docs(e.ctx, id)
	if err != nil {
		return "", err
	}
	if len(docs) == 0 {
		return text, nil
	}
	var b strings.Builder
	b.WriteString(text)
	for i, d := range docs {
		if i == 0 && text != "" {
			b.WriteString(": ")
		} else if i > 0 {
			b.WriteString(" ")
		}
		b.WriteString(html.EscapeString(d))
	}
	return b.String(), nil
}

// parseSatisfiesDoc is the doc attribute of a sysml-satisfies macro: the
// documentation is shown unless the attribute says false. Named (doc=false)
// or the first positional one ([false]). Anything else fails the macro
// (MC-19).
func parseSatisfiesDoc(attrs map[string]any) (bool, error) {
	v, _ := attrs["doc"].(string)
	s := strings.TrimSpace(v)
	switch strings.ToLower(s) {
	case "", "true":
		return true, nil
	case "false":
		return false, nil
	}
	return false, fmt.Errorf("doc %q is not true or false", s)
}
