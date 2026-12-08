// Copyright 2026 Petr Mukhachev
// SPDX-License-Identifier: MIT

package macros

import (
	"context"
	"encoding/base64"
	"errors"
	"fmt"
	"html"
	"strings"

	asciidoctor "github.com/rolling-robot/asciidoctorg"
	"github.com/rolling-robot/sysml-publisher/sysml"
)

// View is the block macro sysml-view::[<view>][], replaced by a view of the
// model as OpenSysML renders it (MC-21): a diagram as a picture, a table
// view as a table. Its renderer attribute names the renderer the view is
// written by: dot (the default, laid out as SVG), mermaid (drawn in the
// browser), or plantuml, d2 and drawio (their source). Without a target it
// shows the page's element, which must then be a view; a target names the
// view as sysml-name does (MC-15). Views are rendered by the host's Views
// (Registry.SetViews).
const View = "sysml-view"

// The renderers sysml-view's renderer attribute names (MC-21). RendererDOT
// is the default and the only one that needs a program (Graphviz's dot); the
// others are the renderer's source, written by the host's Views.
const (
	RendererDOT      = "dot"
	RendererMermaid  = "mermaid"
	RendererPlantUML = "plantuml"
	RendererD2       = "d2"
	RendererDrawio   = "drawio"
)

// Renderers are the names sysml-view's renderer attribute takes, the default
// first.
func Renderers() []string {
	return []string{RendererDOT, RendererMermaid, RendererPlantUML, RendererD2, RendererDrawio}
}

// ViewRole is the role of the block a view is put in, for styling.
const ViewRole = "sysml-view"

// AttrView is the attribute of the block a view is put in (MC-21): the
// view's qualified name. As links are anchor nodes (AttrLink), a view is an
// ordinary node the document's converter writes: a diagram an image block,
// whose target is the SVG as a data: URI, a table view a table, a view a
// renderer writes as source a listing or, for mermaid, a pre the site draws.
// html5 writes the diagram as <img src="data:...">; a converter for another
// output can tell the block by AttrView and write the picture its own way
// (Confluence's <ac:image> with an attachment), taking the SVG from
// ViewSVG and a renderer's source from ViewSource.
const AttrView = "sysml-view"

// AttrViewRenderer is the attribute of the block a view a renderer writes as
// source is put in: the renderer's name (mermaid, plantuml, d2, drawio). It
// is absent from an SVG picture and a table.
const AttrViewRenderer = "sysml-view-renderer"

// AttrViewSource is the attribute of the block a view a renderer writes as
// source is put in: the renderer's source text, for an output that renders
// it itself.
const AttrViewSource = "sysml-view-source"

// Views renders the views sysml-view shows (MC-21).
type Views interface {
	// Render renders the view with that qualified name with the default
	// renderer, dot: a diagram as SVG, a table view as a table. Its error is
	// the macro's message (MC-19): it says what went wrong, not which macro.
	Render(ctx context.Context, qualifiedName string) (*Rendering, error)
}

// RendererViews is a Views that renders a view with a named renderer
// (Renderers): sysml-view's renderer attribute asks for one (MC-21). A host
// that implements only Views renders the default renderer and names no
// others.
type RendererViews interface {
	// RenderWith renders the view with that qualified name with the named
	// renderer. RendererDOT means the same as Render; the others answer
	// source in Rendering.Source. A view the renderer is not written in is
	// an error, as the renderer gives it, not another form.
	RenderWith(ctx context.Context, qualifiedName, renderer string) (*Rendering, error)
}

// Rendering is a rendered view: a diagram, a table, or a renderer's source.
type Rendering struct {
	// SVG is a diagram, as a standalone SVG document; nil for a table or a
	// source rendering.
	SVG []byte
	// Table is a table view's cells, row by row, the header row first.
	Table [][]string
	// Source is a view written as text by a renderer other than dot
	// (mermaid, plantuml, d2, drawio), for the page or the output to render
	// or show; empty for a diagram and a table.
	Source string
	// Renderer is the renderer Source is written in; empty for a diagram and
	// a table.
	Renderer string
}

// errNoViews is the message of a sysml-view used where the host renders no
// views.
var errNoViews = errors.New("views are not rendered here (no view renderer)")

// SetViews makes v render the views of sysml-view (MC-21). Without it, the
// macro fails (MC-19). A v that is also a RendererViews renders the renderer
// the macro names; another renders the default renderer only.
func (r *Registry) SetViews(v Views) { r.e.views = v }

// viewMetaclass is the metaclass of the elements sysml-view shows.
const viewMetaclass = "ViewUsage"

func registerView(g *asciidoctor.ExtensionGroup, e *env) {
	block(g, e, View, nil, viewWritten,
		func(c call[asciidoctor.StructuralNode]) (asciidoctor.StructuralNode, error) {
			v, err := viewTarget(c.target, c.element, e)
			if err != nil {
				return nil, err
			}
			if e.views == nil {
				return nil, errNoViews
			}
			renderer, err := viewRenderer(c.attrs)
			if err != nil {
				return nil, err
			}
			qn, err := e.names.qualifiedName(v.ID)
			if err != nil {
				return nil, err
			}
			r, err := e.renderView(qn, renderer)
			if err != nil {
				return nil, err
			}
			got := r.Renderer
			if got == "" {
				got = renderer
			}
			var b asciidoctor.StructuralNode
			switch {
			case r.SVG != nil:
				var name string
				if name, err = e.names.name(v.ID); err == nil {
					b, err = viewDiagram(c.parent, r.SVG, name)
				}
			case r.Table != nil:
				b, err = viewTable(c.parent, r.Table)
			case r.Source != "":
				b, err = viewSource(c.parent, r.Source, got)
			default:
				return nil, fmt.Errorf("the %s renderer gave no rendering of %s", got, qn)
			}
			if err != nil {
				return nil, err
			}
			// The parser keeps a block macro's block as made, without the
			// macro's attributes or the title written above it (.Title).
			b.AddRole(ViewRole)
			b.SetAttr(AttrView, qn, true)
			if title, ok := c.attrs["title"].(string); ok {
				b.SetTitle(title)
			}
			return b, nil
		})
}

// renderView renders the view with the named renderer: the default through
// Views, another through RendererViews. A host that names no renderers fails
// the macro rather than quietly writing the default one.
func (e *env) renderView(qualifiedName, renderer string) (*Rendering, error) {
	if renderer == RendererDOT {
		return e.views.Render(e.ctx, qualifiedName)
	}
	rv, ok := e.views.(RendererViews)
	if !ok {
		return nil, fmt.Errorf("renderer %q is not available here; the view renderer names no renderers", renderer)
	}
	return rv.RenderWith(e.ctx, qualifiedName, renderer)
}

// viewRenderer is the renderer a sysml-view names with its renderer
// attribute, dot without one; case-insensitive and trimmed. An unknown
// renderer is the macro's failure, naming the ones it takes.
func viewRenderer(attrs map[string]any) (string, error) {
	name, _ := attrs["renderer"].(string)
	name = strings.ToLower(strings.TrimSpace(html.UnescapeString(name)))
	if name == "" {
		return RendererDOT, nil
	}
	for _, renderer := range Renderers() {
		if name == renderer {
			return name, nil
		}
	}
	return "", fmt.Errorf("renderer %q is not one this macro renders with; write renderer=%s",
		name, strings.Join(Renderers(), ", "))
}

// viewWritten is the macro as written, with its renderer when it names one.
func viewWritten(name, sep, target string, attrs map[string]any) string {
	renderer, _ := attrs["renderer"].(string)
	renderer = strings.TrimSpace(html.UnescapeString(renderer))
	if renderer == "" {
		return name + sep + target + "[]"
	}
	return name + sep + target + "[renderer=" + renderer + "]"
}

// svgDataURI is how a diagram's SVG is put in its image block's target.
const svgDataURI = "data:image/svg+xml;base64,"

// viewDiagram is a diagram as an image block: its target the SVG as a
// data: URI, so the picture needs no file, its alternative text the view's
// name.
func viewDiagram(parent asciidoctor.StructuralNode, svg []byte, name string) (asciidoctor.StructuralNode, error) {
	return asciidoctor.CreateImageBlock(parent, asciidoctor.Attributes{
		"target": svgDataURI + base64.StdEncoding.EncodeToString(svg),
		"alt":    name,
	}, nil)
}

// viewSource is a view a renderer writes as source: a pre of class mermaid,
// which the site's mermaid.js draws, for mermaid; a listing of the source
// for plantuml, d2 and drawio. The block carries the renderer and its source
// (AttrViewRenderer, AttrViewSource), for an output that renders it itself.
// Mermaid is put in an open block, since a pass block shows no title (MC-21).
func viewSource(parent asciidoctor.StructuralNode, source, renderer string) (asciidoctor.StructuralNode, error) {
	var b asciidoctor.StructuralNode
	var err error
	if renderer == RendererMermaid {
		if b, err = asciidoctor.CreateOpenBlock(parent, nil, nil, nil); err != nil {
			return nil, err
		}
		pass, err := asciidoctor.CreatePassBlock(b,
			`<pre class="mermaid">`+html.EscapeString(source)+`</pre>`, nil, nil)
		if err != nil {
			return nil, err
		}
		b.Append(pass)
	} else {
		b, err = asciidoctor.CreateListingBlock(parent, source,
			asciidoctor.Attributes{}.Set("style", "source").Set("language", renderer), nil)
	}
	if err != nil {
		return nil, err
	}
	b.SetAttr(AttrViewRenderer, renderer, true)
	b.SetAttr(AttrViewSource, source, true)
	return b, nil
}

// ViewSVG is the SVG of a diagram sysml-view put in, for a converter that
// writes it elsewhere than in the page (an attachment): n is the image
// block, carrying AttrView. ok is false for any other node.
func ViewSVG(n asciidoctor.Node) (svg []byte, ok bool) {
	if _, isView := n.Attr(AttrView).(string); !isView {
		return nil, false
	}
	target, _ := n.Attr("target").(string)
	data, isSVG := strings.CutPrefix(target, svgDataURI)
	if !isSVG {
		return nil, false
	}
	svg, err := base64.StdEncoding.DecodeString(data)
	return svg, err == nil
}

// ViewSource is the source of a view sysml-view put in with a renderer other
// than dot (mermaid, plantuml, d2, drawio), and the renderer that wrote it,
// for an output that renders it itself: n is the block, carrying AttrView. ok
// is false for an SVG picture, a table or any other node.
func ViewSource(n asciidoctor.Node) (source, renderer string, ok bool) {
	if _, isView := n.Attr(AttrView).(string); !isView {
		return "", "", false
	}
	source, _ = n.Attr(AttrViewSource).(string)
	renderer, _ = n.Attr(AttrViewRenderer).(string)
	return source, renderer, source != ""
}

// viewTarget is the view a sysml-view target names (MC-15), or the element
// whose context the macro runs in without a target; an element that is no
// view fails the macro.
func viewTarget(target string, n element, e *env) (sysml.Ref, error) {
	if target == "" {
		p, err := e.m.Props(e.ctx, n.id, "name")
		if err != nil {
			return sysml.Ref{}, err
		}
		if p.Element.Metaclass != viewMetaclass {
			return sysml.Ref{}, fmt.Errorf("the element %s is a %s, not a view; name a view", n.qualifiedName, p.Element.Metaclass)
		}
		return p.Element, nil
	}
	isView := func(r sysml.Ref) bool { return r.Metaclass == viewMetaclass }
	v, err := e.names.resolve(target, n, isView)
	if !errors.Is(err, errNoSuchName) {
		return v, err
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

// viewTable is a table view as an AsciiDoc table: the first row is the
// header. Cells are model text, escaped and passed through.
func viewTable(parent asciidoctor.StructuralNode, rows [][]string) (asciidoctor.StructuralNode, error) {
	if len(rows) == 0 {
		return nil, errors.New("the table view has no columns")
	}
	tbl, err := asciidoctor.CreateTable(parent, nil)
	if err != nil {
		return nil, err
	}
	cols := make([]*asciidoctor.Column, len(rows[0]))
	for i := range cols {
		if cols[i], err = asciidoctor.CreateTableColumn(tbl, i, nil); err != nil {
			return nil, err
		}
		tbl.AddColumn(cols[i])
	}
	for i, row := range rows {
		section := asciidoctor.TableBody
		if i == 0 {
			section = asciidoctor.TableHeader
		}
		cells := make([]*asciidoctor.Cell, len(cols))
		for j, col := range cols {
			text := ""
			if j < len(row) {
				text = row[j]
			}
			if cells[j], err = asciidoctor.CreateTableCell(col, passthrough(html.EscapeString(text)), nil); err != nil {
				return nil, err
			}
		}
		tbl.AddRow(section, cells...)
	}
	tbl.AssignColumnWidths()
	return tbl, nil
}
