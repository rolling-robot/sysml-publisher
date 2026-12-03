// Copyright 2026 Petr Mukhachev
// SPDX-License-Identifier: MIT

package macros

import (
	asciidoctor "github.com/rolling-robot/asciidoctorg"
)

// Satisfies is the block macro sysml-satisfies::[<element>][], the reverse
// of sysml-satisfied-by: a bullet list of the requirements the element
// satisfies — every satisfy usage whose satisfier (the feature written in
// its by) is the element, or, when the satisfy writes no by, whose owner it
// is (`satisfy req;` in a part asserts the part) (MC-32), each linked to
// its page (MC-18). Any element can satisfy, so the target — the page's
// element without one, else the element the target names (MC-15) — is not
// checked to be a requirement.
const Satisfies = "sysml-satisfies"

// SatisfiesRole is the role of the list, for styling.
const SatisfiesRole = "sysml-satisfies"

func registerSatisfies(g *asciidoctor.ExtensionGroup, e *env) {
	block(g, e, Satisfies, nil, nil,
		func(c call[asciidoctor.StructuralNode]) (asciidoctor.StructuralNode, error) {
			id := c.page.id
			if c.target != "" {
				var err error
				if id, err = nameTarget(c.target, c.page, e); err != nil {
					return nil, err
				}
			}
			idx, err := e.reqs()
			if err != nil {
				return nil, err
			}
			return reqList(c, e, SatisfiesRole, idx.satisfied(id))
		})
}
