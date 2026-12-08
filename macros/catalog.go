// Copyright 2026 Petr Mukhachev
// SPDX-License-Identifier: MIT

package macros

import (
	"context"
	"errors"
	"fmt"
	"html"
	"sort"

	asciidoctor "github.com/rolling-robot/asciidoctorg"
	"github.com/rolling-robot/sysml-publisher/sysml"
)

// Catalog is the block macro sysml-catalog::[<view>][], replaced by a table
// of a view's exposed elements: one row per element of the exposed tree that
// carries the view's filter metadata, with a Name column and one column per
// metadata def attribute (MC-24). The target names the view as sysml-name
// names an element (MC-15), the element whose context the macro runs in
// without one; it must be a view typed by the standard library's GridView,
// directly or through a view definition specializing it. The exposed root
// and the filter come solely from the view element and its expose / filter,
// so the user never re-states them.
const Catalog = "sysml-catalog"

// CatalogRole is the role of the block holding the catalog table, for
// styling.
const CatalogRole = "sysml-catalog"

// gridViewDef is the standard-library view definition a catalog's view is
// typed by. A view's type reference carries the library qualified name, so
// the check needs no read of the library element (AGENTS.md §13).
const gridViewDef = "StandardViewDefinitions::GridView"

func registerCatalog(g *asciidoctor.ExtensionGroup, e *env) {
	block(g, e, Catalog, nil, nil,
		func(c call[asciidoctor.StructuralNode]) (asciidoctor.StructuralNode, error) {
			return e.catalogTable(c)
		})
}

// catalogView is the view a sysml-catalog shows the catalog of (MC-24): the
// view the target names, read as sysml-name reads an element (MC-15), or the
// element whose context the macro runs in without one (MC-2). The view must
// be a ViewUsage typed by the library's GridView; a target naming no view,
// or a view typed by anything else, fails the macro.
func catalogView(target string, n element, e *env) (sysml.Ref, error) {
	if target == "" {
		p, err := e.m.Props(e.ctx, n.id, "name")
		if err != nil {
			return sysml.Ref{}, err
		}
		if p.Element.Metaclass != viewMetaclass {
			return sysml.Ref{}, fmt.Errorf("the element %s is a %s, not a view; a catalog is a view's exposed elements", n.qualifiedName, p.Element.Metaclass)
		}
		return gridViewTyped(p.Element, e)
	}
	isView := func(r sysml.Ref) bool { return r.Metaclass == viewMetaclass }
	v, err := e.names.resolve(target, n, isView)
	if !errors.Is(err, errNoSuchName) {
		if err != nil {
			return sysml.Ref{}, err
		}
		return gridViewTyped(v, e)
	}
	// No view of that name: say what the name is, if anything.
	other, err2 := e.names.resolve(target, n, nil)
	if err2 != nil {
		return sysml.Ref{}, err
	}
	qn, err2 := e.names.qualifiedName(other.ID)
	if err2 != nil {
		return sysml.Ref{}, err2
	}
	return sysml.Ref{}, fmt.Errorf("%s is a %s, not a view", qn, other.Metaclass)
}

// gridViewTyped is the view when it is typed by the library's GridView, the
// error saying so when it is not.
func gridViewTyped(v sysml.Ref, e *env) (sysml.Ref, error) {
	ok, err := e.typedByGridView(v.ID)
	if err != nil {
		return sysml.Ref{}, err
	}
	if !ok {
		return sysml.Ref{}, fmt.Errorf("the view %s is not typed by %s; a catalog is a GridView's exposed elements", v.QualifiedName, gridViewDef)
	}
	return v, nil
}

// typedByGridView is whether the view's types — those it gets through
// typing, subsetting or redefinition (the API's derived type answer) —
// reach the library's GridView: each type checked as written, and, for a
// model element, the generals its owned specializations name, breadth
// first, so a view typed by a specializing view definition passes. The walk
// never reads a library element (AGENTS.md §13): its references are checked
// as they are, and a library element's own generals are unread.
func (e *env) typedByGridView(viewID string) (bool, error) {
	types, err := e.m.Types(e.ctx, viewID)
	if err != nil {
		return false, err
	}
	seen := map[string]bool{}
	queue := types
	for len(queue) > 0 {
		r := queue[0]
		queue = queue[1:]
		if isGridView(r) {
			return true, nil
		}
		if !e.m.Contains(r.ID) || seen[r.ID] {
			continue
		}
		seen[r.ID] = true
		p, err := e.m.Props(e.ctx, r.ID, "ownedSpecialization")
		if err != nil {
			return false, err
		}
		for _, s := range p.Refs("ownedSpecialization") {
			sp, err := e.m.Props(e.ctx, s.ID, "general")
			if errors.Is(err, sysml.ErrNoSuchElement) {
				continue // a library relationship that cannot be read (§13, 12)
			}
			if err != nil {
				return false, err
			}
			queue = append(queue, sp.Ref("general"))
		}
	}
	return false, nil
}

// isGridView is whether the reference is the library's GridView: the
// reference carries the qualified name, so no library read is made.
func isGridView(r sysml.Ref) bool {
	return r.Metaclass == "ViewDefinition" && r.QualifiedName == gridViewDef
}

// exposure is one view's expose: the root the view exposes and whether it
// is recursive (a ** expose, the whole subtree) or direct (a * expose, the
// root's members only).
type exposure struct {
	root      sysml.Ref
	recursive bool
}

// viewExposure reads a view element's exposes: one per NamespaceExpose
// (direct) or MembershipExpose (recursive) relationship, in declaration
// order, so a view with several expose statements exposes all of their
// roots. An expose statement none of whose roots can be read is skipped;
// a view with none that can is an error.
func viewExposure(ctx context.Context, m *sysml.Model, viewID string) ([]exposure, error) {
	p, err := m.Props(ctx, viewID, "ownedRelationship")
	if err != nil {
		return nil, err
	}
	var out []exposure
	for _, r := range p.Refs("ownedRelationship") {
		switch r.Metaclass {
		case "NamespaceExpose":
			ep, err := m.Props(ctx, r.ID, "memberNamespace", "importedNamespace")
			if err != nil {
				return nil, err
			}
			if root := ep.Ref("memberNamespace"); root.ID != "" {
				out = append(out, exposure{root: root})
			} else if root := ep.Ref("importedNamespace"); root.ID != "" {
				out = append(out, exposure{root: root})
			}
		case "MembershipExpose":
			ep, err := m.Props(ctx, r.ID, "importedMembership")
			if err != nil {
				return nil, err
			}
			if member := ep.Ref("importedMembership"); member.ID != "" {
				mp, err := m.Props(ctx, member.ID, "memberElement")
				if err != nil {
					return nil, err
				}
				if root := mp.Ref("memberElement"); root.ID != "" {
					out = append(out, exposure{root: root, recursive: true})
				}
			}
		}
	}
	if len(out) == 0 {
		return nil, errors.New("this view exposes nothing")
	}
	return out, nil
}

// viewFilter reads a view element's filter: the metadata def its
// ElementFilterMembership condition requires (the @<def> the condition's
// input feature is typed by).
func viewFilter(ctx context.Context, m *sysml.Model, viewID string) (sysml.Ref, error) {
	p, err := m.Props(ctx, viewID, "ownedRelationship")
	if err != nil {
		return sysml.Ref{}, err
	}
	for _, r := range p.Refs("ownedRelationship") {
		if r.Metaclass != "ElementFilterMembership" {
			continue
		}
		fp, err := m.Props(ctx, r.ID, "condition")
		if err != nil {
			return sysml.Ref{}, err
		}
		cond := fp.Ref("condition")
		if cond.ID == "" {
			continue
		}
		cp, err := m.Props(ctx, cond.ID, "feature")
		if err != nil {
			return sysml.Ref{}, err
		}
		for _, pin := range cp.Refs("feature") {
			pp, err := m.Props(ctx, pin.ID, "type")
			if err != nil {
				return sysml.Ref{}, err
			}
			for _, ty := range pp.Refs("type") {
				if ty.Metaclass == "MetadataDefinition" {
					return ty, nil
				}
			}
		}
	}
	return sysml.Ref{}, errors.New("this view has no element filter")
}

// catalogTable is the catalog of the view the target named or the context
// element: its exposed elements that carry the view's filter metadata, as a
// table with a Name column and one column per filter-def attribute.
func (e *env) catalogTable(c call[asciidoctor.StructuralNode]) (asciidoctor.StructuralNode, error) {
	v, err := catalogView(c.target, c.element, e)
	if err != nil {
		return nil, err
	}
	ex, err := viewExposure(e.ctx, e.m, v.ID)
	if err != nil {
		return nil, err
	}
	filter, err := viewFilter(e.ctx, e.m, v.ID)
	if err != nil {
		return nil, err
	}
	exposed, err := e.exposedElements(e.ctx, ex)
	if err != nil {
		return nil, err
	}
	var rows []sysml.Ref
	for _, el := range exposed {
		us, err := e.md.usages(el.ID, filter.ID)
		if err != nil {
			return nil, err
		}
		if len(us) > 0 {
			rows = append(rows, el)
		}
	}
	if len(rows) == 0 {
		return nil, nil // nothing to show; the line is dropped (MC-12)
	}
	cols, err := e.catalogColumns(filter.ID)
	if err != nil {
		return nil, err
	}
	return e.catalogTableOf(c.parent, c.page.id, filter.ID, rows, cols)
}

// exposedElements are the elements of the view's exposed trees, in order:
// per expose statement, the direct members of its root for a * expose, the
// whole subtree (BFS, member declaration order) for a ** expose, the root
// itself first in both — each element once, however many exposes reach it.
func (e *env) exposedElements(ctx context.Context, exs []exposure) ([]sysml.Ref, error) {
	var out []sysml.Ref
	seen := map[string]bool{}
	for _, ex := range exs {
		if ex.root.ID != "" && e.m.Contains(ex.root.ID) && !seen[ex.root.ID] {
			out = append(out, ex.root)
			seen[ex.root.ID] = true
		}
		members, err := e.m.Members(ctx, ex.root.ID)
		if err != nil {
			return nil, err
		}
		if !ex.recursive {
			for _, m := range members {
				if e.m.Contains(m.ID) && !seen[m.ID] {
					seen[m.ID] = true
					out = append(out, m)
				}
			}
			continue
		}
		queue := members
		for len(queue) > 0 {
			cur := queue[0]
			queue = queue[1:]
			if !e.m.Contains(cur.ID) || seen[cur.ID] {
				continue
			}
			seen[cur.ID] = true
			out = append(out, cur)
			next, err := e.m.Members(ctx, cur.ID)
			if err != nil {
				return nil, err
			}
			queue = append(queue, next...)
		}
	}
	return out, nil
}

// catalogColumn is one metadata def attribute shown as a catalog column, with
// its presentation label and order.
type catalogColumn struct {
	attr  sysml.Ref
	label string
	order int
}

// catalogColumns are the columns of a catalog: the filter def's attributes,
// each with its presentation label (the redefined attribute's rep body, else
// its name) and order, ordered by order ascending.
func (e *env) catalogColumns(filterID string) ([]catalogColumn, error) {
	attrs, err := e.md.attributes(filterID)
	if err != nil {
		return nil, err
	}
	var cols []catalogColumn
	for _, a := range attrs {
		label, err := e.md.label(a.ID)
		if err != nil {
			return nil, err
		}
		if label == "" {
			if label, err = e.names.name(a.ID); err != nil {
				return nil, err
			}
		}
		order, err := e.md.order(a.ID)
		if err != nil {
			return nil, err
		}
		cols = append(cols, catalogColumn{attr: a, label: label, order: order})
	}
	sort.SliceStable(cols, func(i, j int) bool { return cols[i].order < cols[j].order })
	return cols, nil
}

// catalogTableOf is the catalog table: a Name column (each cell the element's
// name, linked to its page), then one column per metadata attribute, its
// header the presentation label, its cells the element's value for the
// attribute — bound, else the def's default/fixed, else "(no value)".
func (e *env) catalogTableOf(parent asciidoctor.StructuralNode, from, filterID string, rows []sysml.Ref, cols []catalogColumn) (*asciidoctor.Table, error) {
	tbl, err := asciidoctor.CreateTable(parent, nil)
	if err != nil {
		return nil, err
	}
	colsFor := make([]*asciidoctor.Column, len(cols)+1)
	for i := range colsFor {
		if colsFor[i], err = asciidoctor.CreateTableColumn(tbl, i, nil); err != nil {
			return nil, err
		}
		tbl.AddColumn(colsFor[i])
	}
	cell := func(col *asciidoctor.Column, text string) (*asciidoctor.Cell, error) {
		return asciidoctor.CreateTableCell(col, text, nil)
	}
	noValue := `<span class="no-value">` + html.EscapeString(NoValue) + `</span>`
	// valueOf is the element's value for a metadata attribute: bound on its
	// filter usage, else the filter def's (default or fixed), else "(no value)".
	valueOf := func(u, attr string) string {
		if u == "" {
			return noValue
		}
		expr, err := e.md.value(u, attr)
		if err != nil || expr == "" {
			return noValue
		}
		text, err := e.md.valueText(expr)
		if err != nil || text == "" {
			return noValue
		}
		return html.EscapeString(text)
	}
	// Header: Name, then the attributes' labels.
	header := make([]*asciidoctor.Cell, len(colsFor))
	if header[0], err = cell(colsFor[0], passthrough("Name")); err != nil {
		return nil, err
	}
	for i, c := range cols {
		if header[i+1], err = cell(colsFor[i+1], passthrough(html.EscapeString(c.label))); err != nil {
			return nil, err
		}
	}
	tbl.AddRow(asciidoctor.TableHeader, header...)
	// Body: one row per exposed element carrying the filter metadata.
	for _, row := range rows {
		us, err := e.md.usages(row.ID, filterID)
		if err != nil {
			return nil, err
		}
		usage := ""
		if len(us) > 0 {
			usage = us[0].ID
		}
		name, err := e.names.name(row.ID)
		if err != nil {
			name = row.Name() // a read hiccup: use the raw name
		}
		cells := make([]*asciidoctor.Cell, len(colsFor))
		link, err := e.linkTo(parent, from, row.ID, html.EscapeString(name))
		if err != nil {
			link = html.EscapeString(name)
		}
		if cells[0], err = cell(colsFor[0], passthrough(link)); err != nil {
			return nil, err
		}
		for i, c := range cols {
			if cells[i+1], err = cell(colsFor[i+1], passthrough(valueOf(usage, c.attr.ID))); err != nil {
				return nil, err
			}
		}
		tbl.AddRow(asciidoctor.TableBody, cells...)
	}
	tbl.AddRole(CatalogRole)
	tbl.AssignColumnWidths()
	return tbl, nil
}
