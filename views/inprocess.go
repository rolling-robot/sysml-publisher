// Copyright 2026 Petr Mukhachev
// SPDX-License-Identifier: MIT

// Package views renders SysML v2 views, for the sysml-view macro
// (requirement MC-21): the Service writes a view with
// sysml.Model.RenderView in the renderer the macro names. dot, the default,
// is laid out as SVG by Graphviz's dot; mermaid is the source the page's
// mermaid.js draws; plantuml, d2 and drawio are their source text, which the
// page shows as a listing. Only dot needs a program, and a table view is
// shown as a table only by it: the table and matrix forms (markdown, csv,
// tsv) are not renderers sysml-view offers.
//
//	reg.SetViews(&views.InProcess{Model: m}) // reg from macros.Register
package views

import (
	"context"
	"errors"
	"fmt"
	"os/exec"
	"strings"
	"sync"

	"github.com/Open-MBEE/OpenSysML/client/opensysml"
	"github.com/rolling-robot/sysml-publisher/macros"
	"github.com/rolling-robot/sysml-publisher/sysml"
)

// InProcess renders views with the Service's RenderView, once per view and
// renderer: it is a macros.Views and a macros.RendererViews. Renderings are
// kept, failures included, so a view shown on several pages is rendered once.
// Safe for concurrent use.
type InProcess struct {
	// Model is the open model whose views these are; the Service holds the
	// model and writes the views while the client is open.
	Model *sysml.Model
	// Dot is Graphviz's dot command, which lays a dot rendering out; "" runs
	// "dot" from PATH. Only the dot renderer needs it: the others are their
	// source, and a table is written from the rows the rendering gives.
	Dot string

	mu    sync.Mutex
	cache map[viewAsk]result
}

var (
	_ macros.Views         = (*InProcess)(nil)
	_ macros.RendererViews = (*InProcess)(nil)
)

// viewAsk is one rendering of one view: a view written by two renderers is
// two renderings, kept apart.
type viewAsk struct {
	qualifiedName string
	renderer      string
}

// result is one view's rendering, kept in InProcess.cache: the failure too,
// so a view the service refuses is refused once.
type result struct {
	r   *macros.Rendering
	err error
}

// Render renders the view with that qualified name with the default
// renderer, dot: a diagram as SVG (the rendering's DOT form, then dot
// -Tsvg), else a table, from the rows the rendering gives.
func (v *InProcess) Render(ctx context.Context, qualifiedName string) (*macros.Rendering, error) {
	return v.RenderWith(ctx, qualifiedName, macros.RendererDOT)
}

// RenderWith renders the view with that qualified name with the named
// renderer (macros.Renderers): dot as Render does, mermaid, plantuml, d2 and
// drawio as their source, for the page to draw or show. A view the renderer
// is not written in fails with the renderer's message; no other form is
// written in its place.
func (v *InProcess) RenderWith(ctx context.Context, qualifiedName, renderer string) (*macros.Rendering, error) {
	renderer = strings.ToLower(strings.TrimSpace(renderer))
	if renderer == "" {
		renderer = macros.RendererDOT
	}
	form, ok := viewForm(renderer)
	if !ok {
		return nil, fmt.Errorf("unknown renderer %q; the renderers are %s",
			renderer, strings.Join(macros.Renderers(), ", "))
	}
	v.mu.Lock()
	defer v.mu.Unlock()
	ask := viewAsk{qualifiedName: qualifiedName, renderer: renderer}
	if res, ok := v.cache[ask]; ok {
		return res.r, res.err
	}
	r, err := v.render(ctx, qualifiedName, renderer, form)
	if ctx.Err() != nil {
		return nil, ctx.Err() // not kept: an interrupted rendering says nothing about the view
	}
	if v.cache == nil {
		v.cache = map[viewAsk]result{}
	}
	v.cache[ask] = result{r, err}
	return r, err
}

// viewForm is the form the renderer writes the view in.
func viewForm(renderer string) (string, bool) {
	switch renderer {
	case macros.RendererDOT:
		return opensysml.ViewFormDOT, true
	case macros.RendererMermaid:
		return opensysml.ViewFormMermaid, true
	case macros.RendererPlantUML:
		return opensysml.ViewFormPlantUML, true
	case macros.RendererD2:
		return opensysml.ViewFormD2, true
	case macros.RendererDrawio:
		return opensysml.ViewFormDrawio, true
	}
	return "", false
}

// render asks the service for the view in the renderer's form: dot is laid
// out as SVG, the others answer their source. The dot renderer also shows a
// table view, from its data form: a table is refused a diagram form, and only
// the data says that the view is one. The other renderers write graph views
// only, so a table or matrix view fails with the renderer's message.
func (v *InProcess) render(ctx context.Context, qn, renderer, form string) (*macros.Rendering, error) {
	if v.Model == nil {
		return nil, errors.New("no model to render views from")
	}
	rv, err := v.Model.RenderView(ctx, qn, opensysml.WithForm(form))
	if err == nil && rv.Text != "" {
		if renderer == macros.RendererDOT {
			svg, err := v.layout(ctx, []byte(rv.Text))
			if err != nil {
				return nil, err
			}
			return &macros.Rendering{SVG: svg}, nil
		}
		return &macros.Rendering{Source: rv.Text, Renderer: renderer}, nil
	}
	if err == nil {
		err = fmt.Errorf("the %s rendering is empty", renderer)
	}
	if renderer != macros.RendererDOT {
		return nil, viewMessage(err, qn) // the form's refusal is the answer
	}
	data, dataErr := v.Model.RenderView(ctx, qn)
	if dataErr != nil || len(data.Columns) == 0 {
		return nil, viewMessage(err, qn) // the diagram form's refusal is the answer
	}
	return &macros.Rendering{Table: tableRows(data)}, nil
}

// tableRows is a tabular rendering as a table: its columns as the header
// row, then each row's cells. The cells are copied: the table outlives the
// rendering.
func tableRows(data *opensysml.RenderedView) [][]string {
	rows := make([][]string, 0, len(data.Rows)+1)
	rows = append(rows, append([]string(nil), data.Columns...))
	for _, row := range data.Rows {
		rows = append(rows, append([]string(nil), row.Cells...))
	}
	return rows
}

// layout lays DOT out as SVG with dot -Tsvg.
func (v *InProcess) layout(ctx context.Context, dot []byte) ([]byte, error) {
	return run(exec.CommandContext(ctx, or(v.Dot, "dot"), "-Tsvg"), "dot", dot)
}

// viewMessage is a rendering the service refused, in the macro's words: the
// service's own message, naming the view when the service's does not.
func viewMessage(err error, qualifiedName string) error {
	var status *opensysml.StatusError
	if !errors.As(err, &status) {
		return err
	}
	msg := status.Message
	if !strings.HasPrefix(msg, qualifiedName) {
		msg = qualifiedName + ": " + msg
	}
	return errors.New(msg) // the macro reports the message alone: no cause to keep
}
