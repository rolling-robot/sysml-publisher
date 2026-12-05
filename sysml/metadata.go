// Copyright 2026 Petr Mukhachev
// SPDX-License-Identifier: MIT

package sysml

import (
	"context"
	"strings"
)

// Binding is one value a metadata usage binds to an attribute of its def.
type Binding struct {
	// Text is the value: a string literal's text, or another literal as it
	// is written ("7", "true"); "" for an expression the API does not give
	// a value for.
	Text string
	// String reports that the value is a string literal.
	String bool
}

// Metadata returns what the element's own usage of the metadata def named
// defName binds, by attribute name. ok is false when the element owns no
// such usage.
//
// Annotations the element inherits are not included: an inherited annotation
// is resolved per element over Generals. OpenSysML's inheritedFeature leaves
// metadata usages out where they are owned through an OwningMembership, and
// inheritedMembership has no nearest-first order (AGENTS.md §13).
func (m *Model) Metadata(ctx context.Context, id, defName string) (map[string]Binding, bool, error) {
	members, err := m.Members(ctx, id)
	if err != nil {
		return nil, false, err
	}
	for _, r := range members {
		if r.Metaclass != "MetadataUsage" {
			continue
		}
		p, err := m.Props(ctx, r.ID, "metadataDefinition")
		if err != nil {
			return nil, false, err
		}
		if p.Ref("metadataDefinition").Name() != defName {
			continue
		}
		values, err := m.metadataValues(ctx, r.ID)
		if err != nil {
			return nil, false, err
		}
		return values, true, nil
	}
	return nil, false, nil
}

// metadataValues are the attribute values a metadata usage binds, by
// attribute name: each member that redefines an attribute of the def, the
// first binding of a name winning.
func (m *Model) metadataValues(ctx context.Context, usage string) (map[string]Binding, error) {
	values := map[string]Binding{}
	attrs, err := m.Members(ctx, usage)
	if err != nil {
		return nil, err
	}
	for _, a := range attrs {
		if a.Metaclass != "AttributeUsage" && a.Metaclass != "ReferenceUsage" {
			continue
		}
		name, err := m.Name(ctx, a.ID)
		if err != nil {
			return nil, err
		}
		if name == "" {
			continue
		}
		if _, seen := values[name]; seen {
			continue
		}
		expr, err := m.valueOf(ctx, a.ID)
		if err != nil {
			return nil, err
		}
		if expr == "" {
			continue
		}
		vp, err := m.Props(ctx, expr, "value")
		if err != nil {
			return nil, err
		}
		values[name] = Binding{Text: vp.Str("value"), String: vp.Element.Metaclass == "LiteralString"}
	}
	return values, nil
}

// valueOf is the id of the feature's value expression: its owned member of a
// literal or expression metaclass (AGENTS.md §13, 18), "" when it has none.
func (m *Model) valueOf(ctx context.Context, feature string) (string, error) {
	members, err := m.Members(ctx, feature)
	if err != nil {
		return "", err
	}
	for _, r := range members {
		if strings.HasPrefix(r.Metaclass, "Literal") || strings.HasSuffix(r.Metaclass, "Expression") {
			return r.ID, nil
		}
	}
	return "", nil
}
