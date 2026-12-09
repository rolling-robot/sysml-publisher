// Copyright 2026 Petr Mukhachev
// SPDX-License-Identifier: MIT

package site

import (
	"context"
	"errors"
	"os"
	"path/filepath"
	"reflect"
	"strings"
	"testing"

	"github.com/rolling-robot/sysml-publisher/internal/model"
	"github.com/rolling-robot/sysml-publisher/internal/servicetest"
	"github.com/rolling-robot/sysml-publisher/internal/tree"
	"github.com/rolling-robot/sysml-publisher/macros"
)

func renderSite(t *testing.T, fixture string) *Site {
	return renderSiteOptions(t, fixture, Options{})
}

func renderSiteOptions(t *testing.T, fixture string, o Options) *Site {
	return renderSiteWith(t, fixture, nil, o)
}

// renderSiteViews renders a fixture with views, for the pages that show one.
func renderSiteViews(t *testing.T, fixture string, views macros.Views) *Site {
	t.Helper()
	return renderSiteWith(t, fixture, views, Options{})
}

func renderSiteWith(t *testing.T, fixture string, views macros.Views, o Options) *Site {
	t.Helper()
	m, err := model.Folder{Dir: filepath.Join("..", "..", "testdata", fixture), API: servicetest.API(t)}.Load(t.Context())
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { m.Close() })
	tr, err := tree.Build(t.Context(), m)
	if err != nil {
		t.Fatal(err)
	}
	s, err := Render(t.Context(), tr, nil, views, o)
	if err != nil {
		t.Fatal(err)
	}
	return s
}

func mustContain(t *testing.T, s *Site, file string, wants ...string) {
	t.Helper()
	html := string(s.Files[file])
	if html == "" {
		t.Fatalf("%s not rendered", file)
	}
	for _, w := range wants {
		if !strings.Contains(html, w) {
			t.Errorf("%s does not contain %q", file, w)
		}
	}
}

func TestRenderSmoke(t *testing.T) {
	s := renderSite(t, "smoke")
	want := []string{"Model/aaaa/index.html", "Model/bbb/index.html", "Model/index.html", "Model/pd/index.html", "index.html"}
	if got := s.Pages(); !reflect.DeepEqual(got, want) {
		t.Fatalf("pages = %v, want %v", got, want)
	}
	// pd's own representation, rendered by asciidoctorg as a paragraph.
	mustContain(t, s, "Model/pd/index.html",
		"<h1>Element: pd</h1>",
		`<p class="qualified-name">Model::pd</p>`,
		`<div class="paragraph">`, "Textual representation",
		`href="../../assets/layout.css"`)
	// aaaa shows pd's representation as inherited, with no label (PG-7).
	mustContain(t, s, "Model/aaaa/index.html",
		`<section class="rep inherited">`,
		"Textual representation")
	if strings.Contains(string(s.Files["Model/aaaa/index.html"]), `class="from"`) {
		t.Error("inherited representation has an owner label (PG-7)")
	}
	// The sidebar lists the whole tree, marks the current page, and links
	// the empty ancestor page too (SB-1..3). The branch holding the
	// current page's path is a collapsible details, open (SB-6).
	mustContain(t, s, "Model/aaaa/index.html",
		`<aside class="sidebar"`,
		`<a href="index.html" aria-current="page">Element: aaaa</a>`,
		`<li class="empty"><details data-branch="Model" open><summary><a href="../index.html">Model</a></summary>`,
		`<a href="../bbb/index.html">Element: bbb</a>`)
	mustContain(t, s, "Model/index.html", `<p class="empty-page">`)
	mustContain(t, s, "index.html", "<h1>"+LandingTitle+"</h1>", `<a href="Model/pd/index.html">Element: pd</a>`)
	for _, f := range []string{"assets/asciidoctor.css", "assets/layout.css", "assets/sort.js", "assets/sidebar.js", Marker} {
		if len(s.Files[f]) == 0 {
			t.Errorf("%s missing", f)
		}
	}
	// Every page loads the table-sorting (SB-4) and sidebar-resizing (SB-5)
	// scripts, from the same assets folder as the stylesheets.
	mustContain(t, s, "Model/pd/index.html",
		`<script src="../../assets/sort.js" defer></script>`,
		`<script src="../../assets/sidebar.js" defer></script>`,
		`<div class="sidebar-resize" role="separator" aria-orientation="vertical"`)
}

// The sidebar's branches are collapsible details (SB-6): the branches on the
// current page's path are open, the others closed, a leaf is a plain link,
// and the landing page opens nothing.
func TestSidebarBranchesCollapsible(t *testing.T) {
	s := renderSite(t, "smoke")
	mustContain(t, s, "Model/aaaa/index.html",
		`<details data-branch="Model" open><summary><a href="../index.html">Model</a></summary>`)
	mustContain(t, s, "Model/index.html",
		`<details data-branch="Model" open><summary><a href="index.html" aria-current="page">Model</a></summary>`)
	// The landing page: the branch is there, closed.
	mustContain(t, s, "index.html", `<details data-branch="Model"><summary>`)
	// A leaf is a plain link, no details of its own.
	mustContain(t, s, "Model/aaaa/index.html", `<li><a href="index.html" aria-current="page">Element: aaaa</a></li>`)
	if strings.Contains(string(s.Files["Model/aaaa/index.html"]), `data-branch="Model/aaaa"`) {
		t.Error("leaf aaaa is a branch")
	}
}

func TestHrefEscapesSegments(t *testing.T) {
	from := &tree.Node{Dir: "A/b c"}
	to := &tree.Node{Dir: "A/x#y"}
	if got, want := tree.Href(from, to), "../x%23y/index.html"; got != want {
		t.Errorf("href = %q, want %q", got, want)
	}
}

// canonical joins the base URL and a page's folder (CFG-5); no base URL, no
// canonical link.
func TestCanonical(t *testing.T) {
	cases := []struct{ base, dir, want string }{
		{"https://example.com", "", "https://example.com/"},
		{"https://example.com/", "", "https://example.com/"},
		{"https://example.com/docs", "Model/pd", "https://example.com/docs/Model/pd/"},
		{"https://example.com/docs/", "Model/pd", "https://example.com/docs/Model/pd/"},
		{"https://example.com", "A/b c", "https://example.com/A/b%20c/"},
	}
	for _, c := range cases {
		if got := canonical(c.base, c.dir); got != c.want {
			t.Errorf("canonical(%q, %q) = %q, want %q", c.base, c.dir, got, c.want)
		}
	}
	if got := canonical("", "A"); got != "" {
		t.Errorf("canonical(\"\") = %q, want \"\"", got)
	}
}

// Options' title (CFG-4) is the landing page's and the tabs' suffix; the
// base URL (CFG-5) puts a canonical link on every page.
func TestOptionsTitleAndCanonical(t *testing.T) {
	s := renderSiteOptions(t, "smoke", Options{Title: "Model docs", BaseURL: "https://example.com/docs/"})
	mustContain(t, s, "index.html",
		"<h1>Model docs</h1>",
		`<a class="home" href="index.html" aria-current="page">Model docs</a>`,
		`<link rel="canonical" href="https://example.com/docs/">`)
	mustContain(t, s, "Model/pd/index.html",
		"<title>Element: pd — Model docs</title>",
		`<link rel="canonical" href="https://example.com/docs/Model/pd/">`)
	// Without a base URL no page carries a canonical link.
	s = renderSite(t, "smoke")
	for _, f := range s.Pages() {
		if strings.Contains(string(s.Files[f]), "canonical") {
			t.Errorf("%s has a canonical link without a base URL", f)
		}
	}
}

// The sidebar shows a page's Publisher icon before its title: the ligature
// name in the icon font the model (or the default) names, with the colour the
// model names, or the fallback glyph (SB-7, SB-8).
func TestSidebarIcons(t *testing.T) {
	s := renderSite(t, "icons")
	mustContain(t, s, "Icons/Wheel/index.html",
		// The current page's own icon, with its colour.
		`<a href="index.html" aria-current="page"><span class="icon icon-font" aria-hidden="true" style="color: #0f62fe">settings</span>Wheels</a>`,
		// An inherited one, on a page that does not own the annotation.
		`<a href="../front/index.html"><span class="icon icon-font" aria-hidden="true" style="color: #0f62fe">settings</span>Wheels-2</a>`,
		// A name another icon font has, in that family. (The title's number
		// follows its siblings, so only the prefix is pinned.)
		`<a href="../custom/index.html"><span class="icon icon-font" aria-hidden="true" style="font-family: Font Awesome 6 Free">fa-house</span>Wheels`,
		// The fallback glyph, in no icon font.
		`<a href="../broken/index.html"><span class="icon icon-fallback" aria-hidden="true">💩</span>Wheels`,
		// A Material Symbols name, in the font the site ships for it (SB-8).
		`<a href="../Building/index.html"><span class="icon icon-symbols" aria-hidden="true" style="color: #0f62fe">brick</span>Buildings`,
		// A page with no Publisher has no icon before its title.
		`<a href="../index.html">Icons</a>`)
	// The icon font goes with a site that shows an icon, with its licence …
	if len(s.Files["assets/material-icons.woff2"]) == 0 || len(s.Files["assets/material-icons.LICENSE"]) == 0 {
		t.Error("the icon font or its licence is missing from a site with icons")
	}
	// … and Material Symbols, with its licence, only with an icon that uses
	// it.
	if len(s.Files["assets/material-symbols.woff2"]) == 0 || len(s.Files["assets/material-symbols.LICENSE"]) == 0 {
		t.Error("the symbols font or its licence is missing from a site with a symbols icon")
	}
	// A site with only Material Icons icons carries that font and not the
	// Symbols one.
	legacy := renderSite(t, "icons-legacy")
	if len(legacy.Files["assets/material-icons.woff2"]) == 0 {
		t.Error("a site with Material Icons icons carries no icons font")
	}
	if _, ok := legacy.Files["assets/material-symbols.woff2"]; ok {
		t.Error("a site with only Material Icons icons carries the symbols font")
	}
	// A site without icons carries neither font.
	plain := renderSite(t, "inherit")
	for _, f := range []string{"assets/material-icons.woff2", "assets/material-symbols.woff2"} {
		if _, ok := plain.Files[f]; ok {
			t.Errorf("a site without icons carries %s", f)
		}
	}
}

func TestWriteReplacesOnlyItsOwnFolder(t *testing.T) {
	s := &Site{Files: map[string][]byte{"index.html": []byte("x"), Marker: []byte("m")}}
	root := t.TempDir()

	// A folder the user made is not replaced.
	user := filepath.Join(root, "user")
	if err := os.MkdirAll(user, 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(user, "notes.txt"), []byte("keep"), 0o644); err != nil {
		t.Fatal(err)
	}
	if err := s.Write(user); !errors.Is(err, ErrNotASite) {
		t.Fatalf("Write(user folder) = %v, want ErrNotASite", err)
	}
	if _, err := os.Stat(filepath.Join(user, "notes.txt")); err != nil {
		t.Fatal("the user's file was touched")
	}

	// A new folder is created; a second run replaces it, dropping stale pages.
	out := filepath.Join(root, "site")
	if err := s.Write(out); err != nil {
		t.Fatal(err)
	}
	stale := filepath.Join(out, "Old", "index.html")
	if err := os.MkdirAll(filepath.Dir(stale), 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(stale, []byte("old"), 0o644); err != nil {
		t.Fatal(err)
	}
	if err := s.Write(out); err != nil {
		t.Fatal(err)
	}
	if _, err := os.Stat(stale); !errors.Is(err, os.ErrNotExist) {
		t.Error("stale page survived a rerun (CLI-4)")
	}

	// The folder itself survives a rerun, with the operator's permissions
	// on it: only its contents are cleared (CLI-4) — a folder mounted into
	// a container is a mount point and cannot be removed at all.
	out2 := filepath.Join(root, "mounted")
	if err := os.MkdirAll(out2, 0o777); err != nil {
		t.Fatal(err)
	}
	if err := os.Chmod(out2, 0o777); err != nil { // MkdirAll applies the umask
		t.Fatal(err)
	}
	if err := s.Write(out2); err != nil {
		t.Fatal(err)
	}
	if err := os.Chmod(root, 0o555); err != nil { // the parent, not the folder
		t.Fatal(err)
	}
	if err := s.Write(out2); err != nil {
		t.Fatalf("Write into a folder whose parent is read-only: %v", err)
	}
	if err := os.Chmod(root, 0o700); err != nil { // let TempDir cleanup work
		t.Fatal(err)
	}
	info, err := os.Stat(out2)
	if err != nil {
		t.Fatal(err)
	}
	if info.Mode().Perm() != 0o777 {
		t.Errorf("the site folder's permissions changed on a rerun: %v", info.Mode().Perm())
	}
}

// pd's representation uses sysml-element-name:[], so it renders differently
// on each page that shows it (MC-2, MC-3).
func TestRepresentationRendersPerPage(t *testing.T) {
	s := renderSite(t, "macros")
	mustContain(t, s, "M/pd/index.html", "<p>Name: pd.</p>")
	mustContain(t, s, "M/a_b/index.html", "<p>Name: a&lt;b.</p>")
	mustContain(t, s, "M/unnamed-1/index.html", "<p>Name: Unnamed.</p>")
}

// A failing macro leaves a placeholder on every page that shows it and a
// warning naming the file and line where it is written, the page and the
// macro, and the run goes on (MC-19); the cases are the // notes in
// testdata/macroerror/macroerror.sysml. OpenSysML's wording of the
// evaluation error is not pinned.
func TestMacroFailureLeavesPlaceholder(t *testing.T) {
	s := renderSite(t, "macroerror")
	file := filepath.Join("..", "..", "testdata", "macroerror", "macroerror.sysml")
	// message is empty where it is OpenSysML's.
	want := []struct{ prefix, message string }{
		{file + ":21: M::a: sysml-value:mas[]: ", ""},
		{file + ":21: M::pd: sysml-value:mas[]: ", ""},
		{file + ":26: M::b: sysml-doc::Nothing[]: ", `the model has no element named "Nothing"`},
	}
	if len(s.Warnings) != len(want) {
		t.Fatalf("warnings:\n got %q\nwant %v", s.Warnings, want)
	}
	for i, w := range want {
		got, ok := strings.CutPrefix(s.Warnings[i], w.prefix)
		if !ok || got == "" || (w.message != "" && got != w.message) {
			t.Errorf("warning %d:\n got %q\nwant %q%s", i, s.Warnings[i], w.prefix, w.message)
		}
	}
	mustContain(t, s, "M/a/index.html", `<span class="sysml-failed">sysml-value:mas[]: `)
	mustContain(t, s, "M/pd/index.html", `<span class="sysml-failed">sysml-value:mas[]: `)
	mustContain(t, s, "M/b/index.html",
		`<div class="sysml-failed"><p>sysml-doc::Nothing[]: the model has no element named &#34;Nothing&#34;</p></div>`)
}

// Macro warnings are reported once per page and macro (MC-7); the cases are
// the // notes in testdata/warnings/warnings.sysml.
func TestWarningsOncePerPageAndMacro(t *testing.T) {
	s := renderSite(t, "warnings")
	// Each warning is placed where the macro is first written in the
	// representation that warned first on that page: Tagged's own, else
	// Pump's (PG-7: nearest first).
	file := filepath.Join("..", "..", "testdata", "warnings", "warnings.sysml")
	var want []string
	for _, c := range []struct{ page, position string }{
		{"W::Pump", "25"}, {"W::Tagged", "32"}, {"W::a", "32"}, {"W::b", "25"},
	} {
		want = append(want,
			file+":"+c.position+": "+c.page+": sysml-value:position[]: position is composite; shown as [composite]",
			file+":27: "+c.page+": sysml-value:home[]: home is composite; shown as [composite]")
	}
	if !reflect.DeepEqual(s.Warnings, want) {
		t.Errorf("warnings:\n got %q\nwant %q", s.Warnings, want)
	}
}

// Page titles come from the first representation's document title, with
// macros resolved; untitled-N and -N suffixes number siblings (PG-8, PG-9).
func TestPageTitles(t *testing.T) {
	s := renderSite(t, "titles")
	cases := []struct{ dir, h1, sidebar string }{
		{"T/titled", "Element: titled", "Element: titled"},
		{"T/plain1", "untitled-1", "untitled-1"},
		{"T/plain2", "untitled-2", "untitled-2"},
		{"T/dupA", "Same", "Same"},
		{"T/dupB", "Same-2", "Same-2"},
		// The first representation has no title; the second gives it.
		{"T/two", "Second", "Second"},
		// Inherited: the title is resolved on the usage's page.
		{"T/u", "Element: u", "Element: u"},
		// The heading keeps inline markup; the tab and sidebar do not.
		{"T/markup", "A <strong>bold</strong> &lt;thing&gt;", "A bold &lt;thing&gt;"},
	}
	for _, c := range cases {
		f := c.dir + "/index.html"
		mustContain(t, s, f, "<h1>"+c.h1+"</h1>", "<title>"+c.sidebar+" — "+LandingTitle+"</title>")
		mustContain(t, s, "index.html", ">"+c.sidebar+"</a>")
	}
	// Titles after the one that names the page stay in their bodies (PG-10).
	mustContain(t, s, "T/two/index.html", "<h1>Third</h1>", "Third body.")
	if strings.Contains(string(s.Files["T/two/index.html"]), "<h1>Second</h1>\n<div") {
		t.Error("the title used for the page should not repeat in its body")
	}
	// The empty package page keeps the element name (PG-6).
	mustContain(t, s, "T/index.html", "<h1>T</h1>")
}

// viewRenderers renders the default renderer as a table and each named
// renderer as its source, for the pages of testdata/views.
type viewRenderers struct{}

func (viewRenderers) Render(context.Context, string) (*macros.Rendering, error) {
	return &macros.Rendering{Table: [][]string{{"Element"}, {"x"}}}, nil
}

func (viewRenderers) RenderWith(_ context.Context, _, renderer string) (*macros.Rendering, error) {
	return &macros.Rendering{Source: "flowchart LR\n A --> B\n", Renderer: renderer}, nil
}

// A view the mermaid renderer writes is a pre class mermaid (MC-21), which
// makes the page load the site's mermaid.js, as a figure's page does (MC-25).
func TestViewMermaidLoadsMermaid(t *testing.T) {
	s := renderSiteViews(t, "views", viewRenderers{})
	mustContain(t, s, "V/rendered/index.html", `<pre class="mermaid">`, "flowchart LR")
	if _, ok := s.Files["assets/mermaid.min.js"]; !ok {
		t.Error("the site carries no mermaid.min.js though a page shows a mermaid view")
	}
	mustContain(t, s, "V/rendered/index.html", "mermaid.min.js")
}

// A page whose representation shows a figure (MC-25) loads the site's
// mermaid.js, which draws it; pages without a figure, and the landing page,
// load nothing, and the site carries the asset only when a figure needs it.
func TestMermaidLoadsOnFigurePages(t *testing.T) {
	s := renderSite(t, "figs")
	if _, ok := s.Files["assets/mermaid.min.js"]; !ok {
		t.Error("the site carries no mermaid.min.js though a page shows a figure")
	}
	mustContain(t, s, "F/vehicle/index.html", `<script src="../../assets/mermaid.min.js" defer></script>`)
	if strings.Contains(string(s.Files["F/vehicle/i1/index.html"]), "mermaid.min.js") {
		t.Error("the page of i1 loads mermaid.js though its body has no figure")
	}
	if strings.Contains(string(s.Files["index.html"]), "mermaid.min.js") {
		t.Error("the landing page loads mermaid.js though it shows no figure")
	}

	// A site with no figure carries no asset and no script.
	s = renderSite(t, "ifaces")
	if _, ok := s.Files["assets/mermaid.min.js"]; ok {
		t.Error("the site carries mermaid.min.js though no page shows a figure")
	}
	mustContain(t, s, "I/x/index.html", `<script src="../../assets/sort.js" defer></script>`)
	if strings.Contains(string(s.Files["I/x/index.html"]), "mermaid.min.js") {
		t.Error("the page of x loads mermaid.js though it shows no figure")
	}
}
