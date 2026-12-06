// Copyright 2026 Petr Mukhachev
// SPDX-License-Identifier: MIT

package macros

import (
	"context"
	"errors"
	"fmt"
	"html"
	"slices"
	"strconv"
	"strings"

	asciidoctor "github.com/rolling-robot/asciidoctorg"
	"github.com/rolling-robot/sysml-publisher/sysml"
)

// MetadataTable is the block macro sysml-metadata-table::<metadata def>[],
// replaced by a table of the attributes of that metadata on the element
// whose context the macro runs in: each attribute's name and value, the
// metadata def's value where the element binds none (MC-13).
const MetadataTable = "sysml-metadata-table"

// MetadataTableRole is the role of the block holding the tables, for styling.
const MetadataTableRole = "sysml-metadata-table"

// NoValue is shown for an attribute that has no value.
const NoValue = "(no value)"

func registerMetadataTable(g *asciidoctor.ExtensionGroup, e *env) {
	md := e.md
	block(g, e, MetadataTable, nil, nil,
		func(c call[asciidoctor.StructuralNode]) (asciidoctor.StructuralNode, error) {
			def, err := md.definition(c.target, c.element)
			if err != nil {
				return nil, err
			}
			usages, err := md.usages(c.element.id, def.ID)
			if err != nil {
				return nil, err
			}
			if len(usages) == 0 {
				return nil, nil // the element has no such metadata; the line is dropped
			}
			attrs, err := md.attributes(def.ID)
			if err != nil {
				return nil, err
			}
			// One table per usage; an element rarely carries the same
			// metadata twice, so they share an open block.
			block, err := asciidoctor.CreateOpenBlock(c.parent, nil, asciidoctor.Attributes{"role": MetadataTableRole}, nil)
			if err != nil {
				return nil, err
			}
			for _, u := range usages {
				tbl, err := md.table(block, def, u, attrs)
				if err != nil {
					return nil, err
				}
				block.Append(tbl)
			}
			return block, nil
		})
}

// metadataIndex answers questions about metadata, reading the model through
// Props (DS-4).
type metadataIndex struct {
	ctx   context.Context
	m     *sysml.Model
	names *nameIndex
}

// definition finds the metadata def a macro names, the way every macro reads
// a name (nameIndex.resolve), among metadata defs only: Info, Plant::Info,
// or a short name.
func (md *metadataIndex) definition(target string, n element) (sysml.Ref, error) {
	if target == "" {
		return sysml.Ref{}, fmt.Errorf("no metadata def named; write %s::<metadata def>[]", MetadataTable)
	}
	def, err := md.names.resolve(target, n, func(r sysml.Ref) bool { return r.Metaclass == "MetadataDefinition" })
	if errors.Is(err, errNoSuchName) {
		return sysml.Ref{}, fmt.Errorf("the model has no metadata def %q", target)
	}
	return def, err
}

// usages are the metadata usages the element owns that are typed by def, in
// declaration order. Both @def and the prefix form #def give one.
func (md *metadataIndex) usages(elementID, def string) ([]sysml.Ref, error) {
	members, err := md.m.Members(md.ctx, elementID)
	if err != nil {
		return nil, err
	}
	var out []sysml.Ref
	for _, r := range members {
		if r.Metaclass != "MetadataUsage" {
			continue
		}
		p, err := md.m.Props(md.ctx, r.ID, "metadataDefinition")
		if err != nil {
			return nil, err
		}
		if p.Ref("metadataDefinition").ID == def {
			out = append(out, r)
		}
	}
	return out, nil
}

// attributes are the attributes of id: its own, then those of its
// supertypes, nearest first. One a nearer feature redefines is not repeated,
// transitively: a redefinition may itself redefine another attribute.
//
// The walk stops at standard-library elements, whose reads make OpenSysML
// build a whole library document (AGENTS.md §13, 13); a root that is itself
// a library element is still read, since a macro can name one.
func (md *metadataIndex) attributes(root string) ([]sysml.Ref, error) {
	var features []sysml.Ref
	seen := map[string]bool{}
	visited := map[string]bool{}
	queue := []string{root}
	for len(queue) > 0 {
		id := queue[0]
		queue = queue[1:]
		if visited[id] {
			continue
		}
		visited[id] = true
		if id != root && !md.m.Contains(id) {
			continue
		}
		members, err := md.m.Members(md.ctx, id)
		if err != nil {
			return nil, err
		}
		for _, f := range members {
			if f.Metaclass != "AttributeUsage" && f.Metaclass != "ReferenceUsage" || seen[f.ID] {
				continue
			}
			seen[f.ID] = true
			features = append(features, f)
		}
		supers, err := md.m.Generals(md.ctx, id)
		if err != nil {
			return nil, err
		}
		queue = append(queue, supers...)
	}
	// Every feature a collected feature redefines is not repeated. The
	// relation is followed transitively; a library feature's own
	// redefinitions are not read.
	redefined := map[string]bool{}
	var mark func(string) error
	mark = func(id string) error {
		rs, err := md.m.Redefined(md.ctx, id)
		if err != nil {
			return err
		}
		for _, r := range rs {
			if redefined[r] {
				continue
			}
			redefined[r] = true
			if md.m.Contains(r) {
				if err := mark(r); err != nil {
					return err
				}
			}
		}
		return nil
	}
	for _, f := range features {
		// A library feature's own redefinitions are not read: the walk into
		// a library is what AGENTS.md §13, 13 warns about.
		if !md.m.Contains(f.ID) {
			continue
		}
		if err := mark(f.ID); err != nil {
			return nil, err
		}
	}
	out := features[:0]
	for _, f := range features {
		if !redefined[f.ID] {
			out = append(out, f)
		}
	}
	return out, nil
}

// label is the presentation label of a metadata def attribute: the body of
// its first representation, trimmed; "" when it has none, in which case the
// attribute is named by its own name (the metadata-table and catalog columns).
func (md *metadataIndex) label(attr string) (string, error) {
	reps, err := md.m.Representations(md.ctx, attr)
	if err != nil {
		return "", err
	}
	for _, r := range reps {
		if l := strings.TrimSpace(r.Body); l != "" {
			return l, nil
		}
	}
	return "", nil
}

// order is the value of a def attribute's nested "order" literal, 0 when it
// has none: the column order a catalog sorts its columns by.
func (md *metadataIndex) order(attr string) (int, error) {
	members, err := md.m.Members(md.ctx, attr)
	if err != nil {
		return 0, err
	}
	for _, f := range members {
		names, err := md.names.names(f.ID)
		if err != nil {
			return 0, err
		}
		if !slices.Contains(names, "order") {
			continue
		}
		expr, err := md.valueOf(f.ID)
		if err != nil || expr == "" {
			continue
		}
		p, err := md.m.Props(md.ctx, expr, "value")
		if err != nil {
			return 0, err
		}
		if n, err := strconv.Atoi(p.Str("value")); err == nil {
			return n, nil
		}
	}
	return 0, nil
}

// value is the expression giving attr's value in usage u: the one u binds,
// else the one the metadata def gives (a default, or a fixed = value),
// following the attribute's own redefinitions; "" when there is none.
func (md *metadataIndex) value(u, attr string) (string, error) {
	members, err := md.m.Members(md.ctx, u)
	if err != nil {
		return "", err
	}
	for _, f := range members {
		rs, err := md.m.Redefined(md.ctx, f.ID)
		if err != nil {
			return "", err
		}
		for _, r := range rs {
			if r != attr {
				continue
			}
			if v, err := md.valueOf(f.ID); v != "" || err != nil {
				return v, err
			}
		}
	}
	seen := map[string]bool{}
	for a := attr; a != "" && !seen[a]; {
		seen[a] = true
		if v, err := md.valueOf(a); v != "" || err != nil {
			return v, err
		}
		rs, err := md.m.Redefined(md.ctx, a)
		if err != nil || len(rs) == 0 {
			return "", err
		}
		a = rs[0]
	}
	return "", nil
}

// valueOf is the id of the expression a feature's value is, "" when none.
// The export gives the value expression as the feature's owned member, an
// element of an expression metaclass beside the multiplicity member every
// usage owns and beside any nested feature (a def attribute's
// `attribute order` child is an owned member too); the `value` property
// answers nothing. An expression metaclass is a Literal* or an *Expression
// (the SysML v2 abstract syntax); no *Usage is either.
func (md *metadataIndex) valueOf(feature string) (string, error) {
	mem, err := md.m.Members(md.ctx, feature)
	if err != nil {
		return "", err
	}
	for _, m := range mem {
		if strings.HasPrefix(m.Metaclass, "Literal") || strings.HasSuffix(m.Metaclass, "Expression") {
			return m.ID, nil
		}
	}
	return "", nil
}

// valueText is how a value is shown: a string without its quotes, anything
// else as the model writes it (7, true, Level::low, 1 + 2). The model gives
// no source text for an expression (AGENTS.md §13), so it is written back
// from the expression's parts: literals, references and operators; any
// other expression shows as its metaclass.
func (md *metadataIndex) valueText(expr string) (string, error) {
	return md.exprText(expr, true)
}

func (md *metadataIndex) exprText(expr string, top bool) (string, error) {
	p, err := md.m.Props(md.ctx, expr, "value", "operator", "argument", "referent")
	if err != nil {
		return "", err
	}
	switch mc := p.Element.Metaclass; mc {
	case "LiteralString":
		if top {
			return p.Str("value"), nil
		}
		return `"` + strings.NewReplacer(`\`, `\\`, `"`, `\"`).Replace(p.Str("value")) + `"`, nil
	case "LiteralInteger", "LiteralRational", "LiteralBoolean":
		return p.Str("value"), nil
	case "LiteralInfinity":
		return "*", nil
	case "NullExpression":
		return "null", nil
	case "FeatureReferenceExpression":
		return md.referenceText(p.Ref("referent"))
	case "OperatorExpression":
		args := p.Refs("argument")
		op := p.Str("operator")
		parts := make([]string, len(args))
		for i, a := range args {
			if parts[i], err = md.exprText(a.ID, false); err != nil {
				return "", err
			}
		}
		switch len(parts) {
		case 1:
			if op != "" && 'a' <= op[0] && op[0] <= 'z' {
				return op + " " + parts[0], nil // not x
			}
			return op + parts[0], nil // -x
		case 2:
			if !top {
				return "(" + parts[0] + " " + op + " " + parts[1] + ")", nil
			}
			return parts[0] + " " + op + " " + parts[1], nil
		}
		return mc, nil
	default:
		return mc, nil
	}
}

// referenceText writes a reference: an enumeration literal with its
// enumeration's name (Level::low), anything else by its name.
func (md *metadataIndex) referenceText(r sysml.Ref) (string, error) {
	name, err := md.names.name(r.ID)
	if err != nil {
		return "", err
	}
	owner, err := md.m.Owner(md.ctx, r.ID)
	if err != nil {
		return "", err
	}
	if owner.Metaclass == "EnumerationDefinition" {
		on, err := md.names.name(owner.ID)
		if err != nil {
			return "", err
		}
		return quoteName(on) + "::" + quoteName(name), nil
	}
	return quoteName(name), nil
}

// table is the attribute table of usage u, titled with the metadata def's
// name.
func (md *metadataIndex) table(parent asciidoctor.StructuralNode, def, u sysml.Ref, attrs []sysml.Ref) (*asciidoctor.Table, error) {
	tbl, err := asciidoctor.CreateTable(parent, nil)
	if err != nil {
		return nil, err
	}
	title, err := md.names.name(def.ID)
	if err != nil {
		return nil, err
	}
	tbl.SetTitle(passthrough(html.EscapeString(title)))
	var cols [2]*asciidoctor.Column
	for i := range cols {
		if cols[i], err = asciidoctor.CreateTableColumn(tbl, i, nil); err != nil {
			return nil, err
		}
		tbl.AddColumn(cols[i])
	}
	row := func(section asciidoctor.TableSection, name, value string) error {
		c1, err := asciidoctor.CreateTableCell(cols[0], name, nil)
		if err != nil {
			return err
		}
		c2, err := asciidoctor.CreateTableCell(cols[1], value, nil)
		if err != nil {
			return err
		}
		tbl.AddRow(section, c1, c2)
		return nil
	}
	if err := row(asciidoctor.TableHeader, "Attribute", "Value"); err != nil {
		return nil, err
	}
	for _, a := range attrs {
		value := `<span class="no-value">` + html.EscapeString(NoValue) + `</span>`
		expr, err := md.value(u.ID, a.ID)
		if err != nil {
			return nil, err
		}
		if expr != "" {
			text, err := md.valueText(expr)
			if err != nil {
				return nil, err
			}
			value = html.EscapeString(text)
		}
		name, err := md.names.name(a.ID)
		if err != nil {
			return nil, err
		}
		if err := row(asciidoctor.TableBody, passthrough(html.EscapeString(name)), passthrough(value)); err != nil {
			return nil, err
		}
	}
	tbl.AssignColumnWidths()
	return tbl, nil
}
