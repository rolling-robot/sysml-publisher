// Copyright 2026 Petr Mukhachev
// SPDX-License-Identifier: MIT

package macros

import (
	asciidoctor "github.com/rolling-robot/asciidoctorg"
)

// DerivedFrom is the block macro sysml-derived-from::[<element>][], replaced
// by a bullet list of the requirements the element derives from: the source
// ends of the derivation connections whose target end is the element
// (MC-28), each linked to its page (MC-18).
const DerivedFrom = "sysml-derived-from"

// DerivedFromRole is the role of the list, for styling.
const DerivedFromRole = "sysml-derived-from"

func registerDerivedFrom(g *asciidoctor.ExtensionGroup, e *env) {
	registerReqList(g, e, DerivedFrom, DerivedFromRole,
		func(idx reqIndex, id string) []string { return idx.upstream[id] })
}
