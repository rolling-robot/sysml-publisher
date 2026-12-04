// Copyright 2026 Petr Mukhachev
// SPDX-License-Identifier: MIT

package macros

// The requirement relationship macros (MC-28..MC-32): small block
// macros, one per relationship a requirement takes part in, for the user to
// compose on the requirement's page — derived_from.go, derives.go,
// satisfied_by.go and assumptions.go — and the reverse of satisfied-by,
// satisfies.go, on the satisfier's page. They share the machinery of this
// file: the reqIndex, the whole-model reverse index of requirements to the
// satisfies asserting them and the requirements they derive from, built on
// first use and shared by every page (MC-3), and the target and list
// builders. Each macro's target must be a requirement; a list with nothing
// to show drops the macro line (MC-12); a target that names no element, or
// that is not a requirement, fails the macro (MC-19).

import (
	"errors"
	"fmt"
	"html"
	"slices"

	"github.com/Open-MBEE/OpenSysML/client/opensysml"
	asciidoctor "github.com/rolling-robot/asciidoctorg"
	"github.com/rolling-robot/sysml-publisher/sysml"
)

// reqTarget is the requirement the macro's target names: the element whose
// context the macro runs in without a target (MC-2), else the element the
// target names (MC-15). A target that is not a requirement fails the macro
// (MC-19).
func reqTarget(c call[asciidoctor.StructuralNode], e *env) (string, error) {
	id := c.element.id
	if c.target != "" {
		var err error
		if id, err = nameTarget(c.target, c.element, e); err != nil {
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
func reqList(c call[asciidoctor.StructuralNode], e *env, role string, ids []string, rep *repItems) (asciidoctor.StructuralNode, error) {
	if len(ids) == 0 {
		return nil, nil
	}
	list, err := asciidoctor.CreateList(c.parent, "ulist", asciidoctor.Attributes{"role": role})
	if err != nil {
		return nil, err
	}
	for _, id := range ids {
		var text string
		fromRep := false
		if rep.enabled() {
			if text, err = rep.text(e, id); err != nil {
				return nil, err
			}
			if text != "" {
				fromRep = true
			} else {
				rep.missed()
			}
		}
		if text == "" {
			name, err := e.names.name(id)
			if err != nil {
				return nil, err
			}
			if text, err = e.linkTo(c.parent, c.page.id, id, html.EscapeString(name)); err != nil {
				return nil, err
			}
			text = passthrough(text)
		}
		li, err := addItem(list, id, text, fromRep)
		if err != nil {
			return nil, err
		}
		list.AddItem(li)
	}
	return list, nil
}

// registerReqList registers one of the list macros over reqIndex: the
// target is resolved as reqTarget, and the list holds one item per id pick
// answers, linked (MC-18) or, with the rep attribute, showing the item's
// representation (MC-33); no id, the macro line is dropped (MC-12).
func registerReqList(g *asciidoctor.ExtensionGroup, e *env, name, role string, pick func(reqIndex, string) []string) {
	block(g, e, name, &asciidoctor.MacroOptions{PositionalAttributes: []string{"rep"}}, repWritten,
		func(c call[asciidoctor.StructuralNode]) (asciidoctor.StructuralNode, error) {
			id, err := reqTarget(c, e)
			if err != nil {
				return nil, err
			}
			idx, err := e.reqs()
			if err != nil {
				return nil, err
			}
			rep := repOf(c.attrs)
			list, err := reqList(c, e, role, pick(idx, id), rep)
			if err != nil {
				return nil, err
			}
			if msg := rep.warning(); msg != "" {
				e.warn(Warning{Page: c.page.qualifiedName, Macro: c.macro, Message: msg})
			}
			return list, nil
		})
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

// satisfy is one assertion that a requirement is satisfied.
type satisfy struct {
	qn        string // the satisfy usage's qualified (or positional) name
	owner     string // the id of the element that owns it
	satisfier string // the id of the feature written in its by; "" when none
}

// reqIndex is the whole-model reverse index of requirements to the
// satisfies asserting them and the requirements they derive from, built on
// first use and shared by every page (MC-3, MC-28..MC-32).
type reqIndex struct {
	satisfies  map[string][]satisfy // requirement id -> its satisfies
	satisfying map[string][]string  // element id -> the requirement ids it satisfies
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

// satisfied is the ids of the requirements the element satisfies: the
// requirements of every satisfy whose satisfier (its by) or, when none is
// written, whose owner is the element; a requirement satisfied twice once.
func (idx reqIndex) satisfied(id string) []string {
	return idx.satisfying[id]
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
		satisfying: map[string][]string{},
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
		sid := sat.satisfier
		if sid == "" {
			sid = sat.owner
		}
		if sid != "" && !slices.Contains(idx.satisfying[sid], req) {
			idx.satisfying[sid] = append(idx.satisfying[sid], req)
		}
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
