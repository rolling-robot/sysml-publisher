// Copyright 2026 Petr Mukhachev
// SPDX-License-Identifier: MIT

package macros

import (
	asciidoctor "github.com/rolling-robot/asciidoctorg"
)

// SatisfiedBy is the block macro sysml-satisfied-by::[<element>][],
// replaced by a bullet list of what satisfies the element: for every
// satisfy usage asserting it, the feature written in its by, else the
// element that owns the satisfy (`satisfy req;` in a part asserts its
// subject) (MC-30), each linked (MC-18).
const SatisfiedBy = "sysml-satisfied-by"

// SatisfiedByRole is the role of the list, for styling.
const SatisfiedByRole = "sysml-satisfied-by"

func registerSatisfiedBy(g *asciidoctor.ExtensionGroup, e *env) {
	registerReqList(g, e, SatisfiedBy, SatisfiedByRole,
		func(idx reqIndex, id string) []string { return idx.satisfiers(id) })
}
