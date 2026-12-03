// Copyright 2026 Petr Mukhachev
// SPDX-License-Identifier: MIT

package macros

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

// Requirement is the block macro sysml-requirement::[<element>][], replaced
// by the requirement's details (MC-26): the requirement's name as a
// paragraph, its text (each doc it owns, parsed as AsciiDoc, MC-10), the
// requirements it derives from, what satisfies it, its assumption
// constraints, and the requirements derived from it. Without a target the
// page's element is used, named as MC-15 says. Five boolean attributes show
// or hide the sections after the name — text, upstream, satisfiedBy,
// assumptions and derived; each is shown unless its value is false, off or
// no:
//
//	sysml-requirement::[]                        (every section)
//	sysml-requirement::[req][assumptions=false]  (no assumptions)
//
// A section with nothing to show is left out, as its list would be empty.
// The model is searched once, a reverse index of requirements to the
// satisfies asserting them and the requirements they derive from built on
// first use and shared by every page (MC-3). A target that names no
// element, or that is not a requirement, fails the macro (MC-19).
const Requirement = "sysml-requirement"

// RequirementRole is the role of the block the details are put in, for
// styling.
const RequirementRole = "sysml-requirement"

// reqAttrs are the five boolean attributes, in macro-call order.
var reqAttrs = []string{"text", "upstream", "satisfiedBy", "assumptions", "derived"}

func registerRequirement(g *asciidoctor.ExtensionGroup, e *env) {
	block(g, e, Requirement, nil, reqWritten,
		func(c call[asciidoctor.StructuralNode]) (asciidoctor.StructuralNode, error) {
			id := c.page.id
			if c.target != "" {
				var err error
				if id, err = nameTarget(c.target, c.page, e); err != nil {
					return nil, err
				}
			}
			metaclass, err := e.metaclass(id)
			if err != nil {
				return nil, err
			}
			if !isRequirement(metaclass) {
				return nil, fmt.Errorf("%s is %s %s, not a requirement; name a requirement",
					e.names.qualifiedNameOr(id), indefinite(metaclass), metaclass)
			}
			idx, err := e.reqs()
			if err != nil {
				return nil, err
			}
			return requirementBlock(c, e, id, idx)
		})
}

// isRequirement is whether elements of metaclass type are requirements. A
// SatisfyRequirementUsage is one: it is a RequirementUsage that also asserts
// satisfaction, and it inherits the requirement's representations (PG-7),
// so the macro shows its details too.
func isRequirement(metaclass string) bool {
	switch metaclass {
	case "RequirementUsage", "RequirementDefinition", "SatisfyRequirementUsage":
		return true
	}
	return false
}

// reqWritten is how the macro is written in warnings and placeholders, the
// boolean attributes set on the call included.
func reqWritten(name, sep, target string, attrs map[string]any) string {
	var set []string
	for _, k := range reqAttrs {
		v, ok := attrs[k]
		if !ok || v == nil {
			continue
		}
		set = append(set, k+"="+fmt.Sprintf("%v", v))
	}
	if len(set) == 0 {
		return name + sep + target + "[]"
	}
	return name + sep + target + "[" + strings.Join(set, ",") + "]"
}

// attrShown is whether the boolean attribute k shows its section: shown
// when the attribute is absent or set bare, hidden by false, off or no,
// shown by anything else.
func attrShown(attrs map[string]any, k string) bool {
	v, ok := attrs[k]
	if !ok || v == nil {
		return true
	}
	switch s := v.(type) {
	case bool:
		return s
	case string:
		switch strings.ToLower(s) {
		case "false", "off", "no":
			return false
		}
		return true
	}
	return true
}

// requirementBlock is the open block holding the requirement's details: the
// name paragraph, then the five gated sections, each left out when its list
// would be empty or its attribute hides it (MC-26).
func requirementBlock(c call[asciidoctor.StructuralNode], e *env, id string, idx reqIndex) (asciidoctor.StructuralNode, error) {
	var b strings.Builder

	// The name, as a paragraph, linked to the requirement's page when it has
	// one and is not the page the macro is on.
	name, err := e.m.Name(e.ctx, id)
	if err != nil {
		return nil, err
	}
	if name != "" {
		linked, err := e.linkTo(c.parent, c.page.id, id, html.EscapeString(name))
		if err != nil {
			return nil, err
		}
		b.WriteString(passthrough(linked) + "\n\n")
	}

	if attrShown(c.attrs, "text") {
		docs, err := e.m.Docs(e.ctx, id)
		if err != nil {
			return nil, err
		}
		// Each doc is AsciiDoc on purpose (MC-10): the requirement text is
		// written to be shown, as sysml-doc shows docs.
		for _, d := range docs {
			b.WriteString(d + "\n\n")
		}
	}

	if attrShown(c.attrs, "upstream") {
		if err := reqList(&b, c, e, "Derived from", idx.upstream[id]); err != nil {
			return nil, err
		}
	}
	if attrShown(c.attrs, "satisfiedBy") {
		if err := satisfyList(&b, c, e, idx.satisfies[id]); err != nil {
			return nil, err
		}
	}
	if attrShown(c.attrs, "assumptions") {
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
		writeList(&b, "Assumptions", items)
	}
	if attrShown(c.attrs, "derived") {
		if err := reqList(&b, c, e, "Derived requirements", idx.downstream[id]); err != nil {
			return nil, err
		}
	}

	if b.Len() == 0 {
		return nil, nil // nothing to show; the macro line is dropped (MC-12)
	}
	out, err := asciidoctor.CreateOpenBlock(c.parent, nil, asciidoctor.Attributes{"role": RequirementRole}, nil)
	if err != nil {
		return nil, err
	}
	if err := asciidoctor.ParseContent(out, strings.TrimRight(b.String(), "\n"), nil); err != nil {
		return nil, fmt.Errorf("parsing the details of %s: %w", e.names.qualifiedNameOr(id), err)
	}
	return out, nil
}

// reqList writes one section: a bold label, then one list item per
// requirement, each linked to its page when it has one (MC-18). No item, no
// section.
func reqList(b *strings.Builder, c call[asciidoctor.StructuralNode], e *env, label string, ids []string) error {
	items := make([]string, len(ids))
	for i, id := range ids {
		name, err := e.names.name(id)
		if err != nil {
			return err
		}
		text, err := e.linkTo(c.parent, c.page.id, id, html.EscapeString(name))
		if err != nil {
			return err
		}
		items[i] = passthrough(text)
	}
	writeList(b, label, items)
	return nil
}

// satisfyList writes the Satisfied by section: one item per satisfy usage
// that asserts the requirement, the satisfying feature named; a satisfy
// that writes no by names the part it is owned by (the subject it asserts
// with). No satisfy, no section.
func satisfyList(b *strings.Builder, c call[asciidoctor.StructuralNode], e *env, sats []satisfy) error {
	var items []string
	for _, s := range sats {
		id := s.satisfier
		if id == "" {
			id = s.owner
		}
		if id == "" {
			continue // a satisfy that names no satisfier
		}
		name, err := e.names.name(id)
		if err != nil {
			return err
		}
		text, err := e.linkTo(c.parent, c.page.id, id, html.EscapeString(name))
		if err != nil {
			return err
		}
		items = append(items, passthrough(text))
	}
	writeList(b, "Satisfied by", items)
	return nil
}

// writeList writes one section into b: the label as a bold paragraph, then
// a bullet list of the items, a blank line between them so Asciidoctor does
// not read the list as the label's continuation. No item, no section.
func writeList(b *strings.Builder, label string, items []string) {
	if len(items) == 0 {
		return
	}
	b.WriteString("*" + label + "*\n\n")
	for _, item := range items {
		b.WriteString("* " + item + "\n")
	}
	b.WriteString("\n")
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
// first use and shared by every page (MC-3, MC-26).
type reqIndex struct {
	satisfies  map[string][]satisfy // requirement id -> its satisfies
	upstream   map[string][]string  // requirement id -> what it derives from
	downstream map[string][]string  // requirement id -> what derives from it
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
