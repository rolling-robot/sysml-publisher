// Copyright 2026 Petr Mukhachev
// SPDX-License-Identifier: MIT

package macros

// The requirement macros (MC-28..MC-31): four small block macros, one per
// relationship a requirement takes part in, for the user to compose on the
// requirement's page. They share the reqIndex, the whole-model reverse
// index of requirements to the satisfies asserting them and the
// requirements they derive from, built on first use and shared by every
// page (MC-3). Each macro's target must be a requirement; a list with
// nothing to show drops the macro line (MC-12); a target that names no
// element, or that is not a requirement, fails the macro (MC-19).

import (
	"errors"
	"fmt"
	"html"
	"slices"
	"strings"

	"github.com/Open-MBEE/OpenSysML/client/opensysml"
	asciidoctor "github.com/rolling-robot/asciidoctorg"
	"github.com/rolling-robot/sysml-publisher/sysml"
)

// DerivedFrom is the block macro sysml-derived-from::[<element>][], replaced
// by a bullet list of the requirements the element derives from: the source
// ends of the derivation connections whose target end is the element
// (MC-28), each linked to its page (MC-18).
const DerivedFrom = "sysml-derived-from"

// DerivedFromRole is the role of the list, for styling.
const DerivedFromRole = "sysml-derived-from"

// Derives is the block macro sysml-derives::[<element>][], replaced by a
// bullet list of the requirements derived from the element: the target ends
// of the derivation connections whose source end is the element (MC-29),
// each linked (MC-18).
const Derives = "sysml-derives"

// DerivesRole is the role of the list, for styling.
const DerivesRole = "sysml-derives"

// SatisfiedBy is the block macro sysml-satisfied-by::[<element>][],
// replaced by a bullet list of what satisfies the element: for every
// satisfy usage asserting it, the feature written in its by, else the
// element that owns the satisfy (`satisfy req;` in a part asserts its
// subject) (MC-30), each linked (MC-18).
const SatisfiedBy = "sysml-satisfied-by"

// SatisfiedByRole is the role of the list, for styling.
const SatisfiedByRole = "sysml-satisfied-by"

// Assumptions is the block macro sysml-assumptions::[<element>][], replaced
// by a bullet list of the element's assumption constraints, each as its
// name, a colon and its documentation as escaped plain text, the name alone
// when it has no readable documentation (MC-31; OpenSysML exports no docs
// of assume/require constraint members yet, AGENTS.md §13, 17).
const Assumptions = "sysml-assumptions"

// AssumptionsRole is the role of the list, for styling.
const AssumptionsRole = "sysml-assumptions"

func registerDerivedFrom(g *asciidoctor.ExtensionGroup, e *env) {
	registerReqList(g, e, DerivedFrom, DerivedFromRole,
		func(idx reqIndex, id string) []string { return idx.upstream[id] })
}

func registerDerives(g *asciidoctor.ExtensionGroup, e *env) {
	registerReqList(g, e, Derives, DerivesRole,
		func(idx reqIndex, id string) []string { return idx.downstream[id] })
}

func registerSatisfiedBy(g *asciidoctor.ExtensionGroup, e *env) {
	registerReqList(g, e, SatisfiedBy, SatisfiedByRole,
		func(idx reqIndex, id string) []string { return idx.satisfiers(id) })
}

// registerReqList registers one of the list macros over reqIndex: the
// target is resolved as reqTarget, and the list holds one item per id pick
// answers, linked (MC-18); no id, the macro line is dropped (MC-12).
func registerReqList(g *asciidoctor.ExtensionGroup, e *env, name, role string, pick func(reqIndex, string) []string) {
	block(g, e, name, nil, nil,
		func(c call[asciidoctor.StructuralNode]) (asciidoctor.StructuralNode, error) {
			id, err := reqTarget(c, e)
			if err != nil {
				return nil, err
			}
			idx, err := e.reqs()
			if err != nil {
				return nil, err
			}
			return reqList(c, e, role, pick(idx, id))
		})
}

func registerAssumptions(g *asciidoctor.ExtensionGroup, e *env) {
	block(g, e, Assumptions, nil, nil,
		func(c call[asciidoctor.StructuralNode]) (asciidoctor.StructuralNode, error) {
			id, err := reqTarget(c, e)
			if err != nil {
				return nil, err
			}
			assumed, err := e.m.Props(e.ctx, id, "assumedConstraint")
			if err != nil {
				return nil, err
			}
			var items []string
			for _, a := range assumed.Refs("assumedConstraint") {
				text, err := e.assumptionText(a.ID)
				if err != nil {
					return nil, err
				}
				if text != "" {
					items = append(items, passthrough(text))
				}
			}
			if len(items) == 0 {
				return nil, nil // nothing to list; the macro line is dropped
			}
			list, err := asciidoctor.CreateList(c.parent, "ulist", asciidoctor.Attributes{"role": AssumptionsRole})
			if err != nil {
				return nil, err
			}
			for _, item := range items {
				li, err := asciidoctor.CreateListItem(list, item)
				if err != nil {
					return nil, err
				}
				list.AddItem(li)
			}
			return list, nil
		})
}

// reqTarget is the requirement the macro's target names: the page's element
// without a target (MC-2), else the element the target names (MC-15). A
// target that is not a requirement fails the macro (MC-19).
func reqTarget(c call[asciidoctor.StructuralNode], e *env) (string, error) {
	id := c.page.id
	if c.target != "" {
		var err error
		if id, err = nameTarget(c.target, c.page, e); err != nil {
			return "", err
		}
	}
	metaclass, err := e.metaclass(id)
	if err != nil {
		return "", err
	}
	if !isRequirement(metaclass) {
		return "", fmt.Errorf("%s is %s %s, not a requirement; name a requirement",
			e.names.qualifiedNameOr(id), indefinite(metaclass), metaclass)
	}
	return id, nil
}

// reqList builds the ulist: one item per id, linked to the element's page
// when it has one and is not the page the macro is on (MC-18). No id, no
// list: the macro line is dropped (MC-12).
func reqList(c call[asciidoctor.StructuralNode], e *env, role string, ids []string) (asciidoctor.StructuralNode, error) {
	if len(ids) == 0 {
		return nil, nil
	}
	list, err := asciidoctor.CreateList(c.parent, "ulist", asciidoctor.Attributes{"role": role})
	if err != nil {
		return nil, err
	}
	for _, id := range ids {
		name, err := e.names.name(id)
		if err != nil {
			return nil, err
		}
		text, err := e.linkTo(c.parent, c.page.id, id, html.EscapeString(name))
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

// isRequirement is whether elements of metaclass type are requirements. A
// SatisfyRequirementUsage is one: it is a RequirementUsage that also asserts
// satisfaction, and it inherits the requirement's representations (PG-7),
// so the macros show its details too.
func isRequirement(metaclass string) bool {
	switch metaclass {
	case "RequirementUsage", "RequirementDefinition", "SatisfyRequirementUsage":
		return true
	}
	return false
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

// satisfy is one assertion that a requirement is satisfied.
type satisfy struct {
	qn        string // the satisfy usage's qualified (or positional) name
	owner     string // the id of the element that owns it
	satisfier string // the id of the feature written in its by; "" when none
}

// reqIndex is the whole-model reverse index of requirements to the
// satisfies asserting them and the requirements they derive from, built on
// first use and shared by every page (MC-3, MC-28..MC-31).
type reqIndex struct {
	satisfies  map[string][]satisfy // requirement id -> its satisfies
	upstream   map[string][]string  // requirement id -> what it derives from
	downstream map[string][]string  // requirement id -> what derives from it
}

// satisfiers is the ids of the elements satisfying the requirement: each
// satisfy's satisfying feature, else the element that owns the satisfy
// (its subject); a satisfy naming neither is skipped, a satisfier named
// twice once.
func (idx reqIndex) satisfiers(id string) []string {
	var out []string
	for _, s := range idx.satisfies[id] {
		sid := s.satisfier
		if sid == "" {
			sid = s.owner
		}
		if sid == "" {
			continue
		}
		if !slices.Contains(out, sid) {
			out = append(out, sid)
		}
	}
	return out
}

// reqs is the requirement index, built on first use: one query for every
// SatisfyRequirementUsage, one for every ConnectionUsage, the derivation
// connections among them read once with their ends.
func (e *env) reqs() (reqIndex, error) {
	if e.reqIdx != nil {
		return *e.reqIdx, nil
	}
	idx := reqIndex{
		satisfies:  map[string][]satisfy{},
		upstream:   map[string][]string{},
		downstream: map[string][]string{},
	}
	sats, err := e.m.Query(e.ctx, opensysml.Query{
		Where:  opensysml.InstanceOf("SatisfyRequirementUsage"),
		Select: []string{"satisfiedRequirement", "satisfyingFeature"},
	})
	if err != nil {
		return idx, err
	}
	for _, s := range sats {
		req, err := e.idOf(s.Properties["satisfiedRequirement"])
		if err != nil {
			return idx, err
		}
		if req == "" {
			continue // not an element of this model (a library requirement)
		}
		sat := satisfy{qn: s.ID}
		if sf := s.Properties["satisfyingFeature"]; sf != "" {
			if sat.satisfier, err = e.idOf(sf); err != nil {
				return idx, err
			}
		}
		if sat.satisfier == "" {
			// No by written: the satisfy asserts its subject, which is the
			// element that owns it (`satisfy req;` in a part).
			o, err := e.m.Owner(e.ctx, s.ID)
			if err != nil {
				return idx, err
			}
			sat.owner = o.ID
		}
		idx.satisfies[req] = append(idx.satisfies[req], sat)
	}
	cons, err := e.m.Query(e.ctx, opensysml.Query{Where: opensysml.InstanceOf("ConnectionUsage")})
	if err != nil {
		return idx, err
	}
	for _, con := range cons {
		tp, err := e.m.Props(e.ctx, con.ID, "type")
		if err != nil {
			return idx, err
		}
		if !isDerivationType(tp.Refs("type")) {
			continue
		}
		ends, err := connectorEnds(e, con.ID)
		if err != nil {
			return idx, err
		}
		if len(ends) < 2 {
			continue // an end that connects nothing: not a derivation
		}
		from, err := e.endRequirement(ends[0])
		if err != nil {
			return idx, err
		}
		if from == "" {
			continue
		}
		for _, end := range ends[1:] {
			to, err := e.endRequirement(end)
			if err != nil {
				return idx, err
			}
			if to == "" || to == from {
				continue
			}
			if !slices.Contains(idx.downstream[from], to) {
				idx.downstream[from] = append(idx.downstream[from], to)
			}
			if !slices.Contains(idx.upstream[to], from) {
				idx.upstream[to] = append(idx.upstream[to], from)
			}
		}
	}
	e.reqIdx = &idx
	return idx, nil
}

// isDerivationType is whether a connection is typed by the Requirements
// library's Derivation connection definition, under either spelling of the
// library package (the pinned OpenSysML names RequirementDerivation, the
// current DerivationConnections).
func isDerivationType(types []sysml.Ref) bool {
	for _, t := range types {
		switch t.QualifiedName {
		case "DerivationConnections::Derivation", "RequirementDerivation::Derivation":
			return true
		}
	}
	return false
}

// endRequirement is the requirement an end connects: the last element of
// its chain, "" when the end connects nothing or names no element of this
// model.
func (e *env) endRequirement(end connectorEnd) (string, error) {
	if len(end.path) == 0 {
		return "", nil
	}
	id := end.path[len(end.path)-1]
	if !e.m.Contains(id) {
		return "", nil
	}
	return id, nil
}

// idOf is the id of the element a query answer names by qualified name (or
// positional name), "" when the model has no such element: a library
// requirement a satisfy references is not shown.
func (e *env) idOf(qn string) (string, error) {
	if qn == "" {
		return "", nil
	}
	r, err := e.names.resolve(qn, element{}, nil)
	if errors.Is(err, errNoSuchName) {
		return "", nil
	}
	if err != nil {
		return "", err
	}
	return r.ID, nil
}
