// Copyright 2026 Petr Mukhachev
// SPDX-License-Identifier: MIT

package views_test

import (
	"context"
	"os"
	"os/exec"
	"reflect"
	"strings"
	"testing"

	"github.com/Open-MBEE/OpenSysML/client/opensysml"
	"github.com/rolling-robot/sysml-publisher/internal/servicetest"
	"github.com/rolling-robot/sysml-publisher/macros"
	"github.com/rolling-robot/sysml-publisher/sysml"
	"github.com/rolling-robot/sysml-publisher/views"
)

// These tests render testdata/views through the Service; only the diagram
// runs Graphviz's dot, and a test that lays one out is skipped where it is
// not installed.
func needDot(t *testing.T) {
	t.Helper()
	if _, err := exec.LookPath("dot"); err != nil {
		t.Skipf("dot is not installed: %v", err)
	}
}

// loadViews sends the views fixture to a sysml-grpc service and opens it:
// the model sysml-view renders its views from.
func loadViews(t *testing.T) *sysml.Model {
	t.Helper()
	client, err := opensysml.Dial(servicetest.API(t))
	if err != nil {
		t.Fatal(err)
	}
	content, err := os.ReadFile("../testdata/views/views.sysml")
	if err != nil {
		client.Close()
		t.Fatal(err)
	}
	parsed, err := client.ParseDocuments(t.Context(), []opensysml.Document{
		opensysml.Source("../testdata/views/views.sysml", string(content)),
	})
	if err != nil {
		client.Close()
		t.Fatal(err)
	}
	m, err := sysml.Open(t.Context(), client, parsed)
	if err != nil {
		client.Close() // Open hands the client back when it fails
		t.Fatal(err)
	}
	t.Cleanup(func() { m.Close() })
	return m
}

func TestInProcessDiagram(t *testing.T) {
	needDot(t)
	r, err := (&views.InProcess{Model: loadViews(t)}).Render(t.Context(), "V::sys::interfaces")
	if err != nil {
		t.Fatal(err)
	}
	svg := string(r.SVG)
	if !strings.Contains(svg, "<svg") || !strings.Contains(svg, "<title>V::sys::interfaces</title>") {
		t.Errorf("not the view's SVG: %.300q", svg)
	}
	if r.Table != nil {
		t.Errorf("a diagram with a table %q", r.Table)
	}
}

// A table view's rows: its header, then one row per member of sys.
func TestInProcessTable(t *testing.T) {
	r, err := (&views.InProcess{Model: loadViews(t)}).Render(t.Context(), "V::partsTable")
	if err != nil {
		t.Fatal(err)
	}
	want := [][]string{
		{"Element", "Kind", "Type", "Declared in"},
		{"V::sys::x", "part", "Box", ""},
		{"V::sys::y", "part", "Box", ""},
		{"V::sys::i", "interface", "", ""},
		{"V::sys::interfaces", "view", "", ""},
		{"V::sys::unrendered", "view", "", ""},
	}
	if !reflect.DeepEqual(r.Table, want) {
		t.Errorf("table\n got %q\nwant %q", r.Table, want)
	}
	if r.SVG != nil {
		t.Errorf("a table with an SVG")
	}
}

// A view the service refuses fails with its message, naming the view.
func TestInProcessRefused(t *testing.T) {
	_, err := (&views.InProcess{Model: loadViews(t)}).Render(t.Context(), "V::sys")
	if err == nil || err.Error() != "V::sys: not a view" {
		t.Errorf("error %v, want V::sys: not a view", err)
	}
}

// Only a diagram needs a program: with no dot to run, a table still renders
// and a diagram is named as failing to run.
func TestInProcessNeedsNoProgramForATable(t *testing.T) {
	v := &views.InProcess{Model: loadViews(t), Dot: "/nonexistent/dot"}
	r, err := v.Render(t.Context(), "V::partsTable")
	if err != nil {
		t.Fatalf("a table needs no program: %v", err)
	}
	if len(r.Table) != 6 {
		t.Errorf("table with %d rows, want 6: %q", len(r.Table), r.Table)
	}
	_, err = v.Render(t.Context(), "V::sys::interfaces")
	if err == nil || !strings.HasPrefix(err.Error(), "cannot run dot: ") {
		t.Errorf("error %v, want cannot run dot: ...", err)
	}
}

// The renderers other than dot write the view as their source, with no
// program: mermaid and plantuml and d2 and drawio.
func TestInProcessSourceRenderers(t *testing.T) {
	v := &views.InProcess{Model: loadViews(t)}
	cases := []struct{ renderer, want string }{
		{macros.RendererMermaid, "flowchart"},
		{macros.RendererPlantUML, "@startuml"},
		{macros.RendererD2, ""},
		{macros.RendererDrawio, "<mxfile"},
	}
	for _, c := range cases {
		t.Run(c.renderer, func(t *testing.T) {
			r, err := v.RenderWith(t.Context(), "V::sys::interfaces", c.renderer)
			if err != nil {
				t.Fatal(err)
			}
			if r.Renderer != c.renderer {
				t.Errorf("renderer %q, want %q", r.Renderer, c.renderer)
			}
			if r.Source == "" {
				t.Fatal("no source")
			}
			if c.want != "" && !strings.Contains(r.Source, c.want) {
				t.Errorf("source %.200q lacks %q", r.Source, c.want)
			}
			if r.SVG != nil || r.Table != nil {
				t.Errorf("a source rendering with SVG %t and table %q", r.SVG != nil, r.Table)
			}
		})
	}
}

// dot is the default renderer, and the only one a table view is written by:
// the other renderers write graph views only.
func TestInProcessTableIsDefaultOnly(t *testing.T) {
	v := &views.InProcess{Model: loadViews(t)}
	_, err := v.RenderWith(t.Context(), "V::partsTable", macros.RendererMermaid)
	if err == nil || !strings.HasPrefix(err.Error(), "V::partsTable: ") || !strings.Contains(err.Error(), "not written as mermaid") {
		t.Errorf("error %v, want V::partsTable: ... not written as mermaid", err)
	}
}

// A renderer this tool does not know is refused before the service is asked.
func TestInProcessUnknownRenderer(t *testing.T) {
	_, err := (&views.InProcess{Model: loadViews(t)}).RenderWith(t.Context(), "V::sys::interfaces", "svg")
	want := `unknown renderer "svg"; the renderers are dot, mermaid, plantuml, d2, drawio`
	if err == nil || err.Error() != want {
		t.Errorf("error %v, want %s", err, want)
	}
}

// Renderings are kept per renderer: a view shown as mermaid and as dot is
// rendered twice, and the same renderer once.
func TestInProcessRenderedOncePerRenderer(t *testing.T) {
	m := loadViews(t)
	v := &views.InProcess{Model: m}
	first, err := v.RenderWith(t.Context(), "V::sys::interfaces", macros.RendererMermaid)
	if err != nil {
		t.Fatal(err)
	}
	if err := m.Close(); err != nil { // the cache, not the service, answers again
		t.Fatal(err)
	}
	again, err := v.RenderWith(t.Context(), "V::sys::interfaces", macros.RendererMermaid)
	if err != nil || again != first {
		t.Errorf("second rendering %p, %v; want the first, %p", again, err, first)
	}
	// Another renderer is another rendering: the closed client makes it fail,
	// showing that the mermaid rendering was not kept for dot.
	if _, err := v.RenderWith(t.Context(), "V::sys::interfaces", macros.RendererDOT); err == nil {
		t.Error("dot was answered by the mermaid rendering")
	}
}

// A view is rendered once, however often it is asked for; a failure too.
func TestInProcessRenderedOnce(t *testing.T) {
	m := loadViews(t)
	v := &views.InProcess{Model: m}
	first, err := v.Render(t.Context(), "V::partsTable")
	if err != nil {
		t.Fatal(err)
	}
	if err := m.Close(); err != nil { // would fail if rendered again
		t.Fatal(err)
	}
	again, err := v.Render(t.Context(), "V::partsTable")
	if err != nil || again != first {
		t.Errorf("second rendering %p, %v; want the first, %p", again, err, first)
	}
}

// An interrupted rendering returns the context's error and is not kept.
func TestInProcessCancelled(t *testing.T) {
	v := &views.InProcess{Model: loadViews(t)}
	ctx, cancel := context.WithCancel(t.Context())
	cancel()
	if _, err := v.Render(ctx, "V::partsTable"); err != context.Canceled {
		t.Fatalf("error %v, want context.Canceled", err)
	}
	if _, err := v.Render(t.Context(), "V::partsTable"); err != nil {
		t.Errorf("after the interruption: %v", err)
	}
}

// Without a model there is nothing to render: it is the macro's warning, not
// a panic.
func TestInProcessWithoutAModel(t *testing.T) {
	_, err := (&views.InProcess{}).Render(t.Context(), "V::sys")
	if err == nil || err.Error() != "no model to render views from" {
		t.Errorf("error %v, want no model to render views from", err)
	}
}
