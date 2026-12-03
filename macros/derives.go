// Copyright 2026 Petr Mukhachev
// SPDX-License-Identifier: MIT

package macros

import (
	asciidoctor "github.com/rolling-robot/asciidoctorg"
)

// Derives is the block macro sysml-derives::[<element>][], replaced by a
// bullet list of the requirements derived from the element: the target ends
// of the derivation connections whose source end is the element (MC-29),
// each linked (MC-18).
const Derives = "sysml-derives"

// DerivesRole is the role of the list, for styling.
const DerivesRole = "sysml-derives"

func registerDerives(g *asciidoctor.ExtensionGroup, e *env) {
	registerReqList(g, e, Derives, DerivesRole,
		func(idx reqIndex, id string) []string { return idx.downstream[id] })
}
