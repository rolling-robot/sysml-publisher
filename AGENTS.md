# AGENTS.md — sysml-publisher

Guide for anyone (human or agent) changing this code: what the program does,
how it is built, the rules the code relies on, and an assessment of the
architecture as of December 2026 (the Ruby implementation; it replaced the
original Go one the same month).

The requirements live in `requirements.org` (IDs such as PG-7, MC-10, TBD-9
below refer to it). The user-facing macro reference is `docs/macros.adoc`.
Keep both in step with the code: every behaviour change updates the
requirement it implements, and every macro change updates the reference.

---

## 1. What the program does

`sysml-publish` turns a folder of SysML v2 textual models into a static HTML
site: one page per element that has an AsciiDoc textual representation
(`rep language "asciidoc" /* ... */`), arranged as the model's containment
tree, with the tree as a sidebar on every page. **It does not parse the model
and does not hold one in memory** (DS-1): it reads the files' text and sends
it to a **sysml-grpc** service (OpenSysML), which parses the model, holds it,
and answers the tool's reads over the SysML v2 API surface it serves — Query,
ElementProperties, Evaluate, RenderView. Representation bodies are
AsciiDoc, rendered by the Ruby Asciidoctor gem, and may use `sysml-*` macros
that pull data from the model (names, docs, members, metadata tables,
evaluated attribute values).

```
bin/sysml-publish -api ADDR [-config FILE] [-model DIR] [-out DIR] [-v] [-log-format text|json] [-dot CMD] [-drawio CMD]
# -api is required: the address of a sysml-grpc service (CLI-9); defaults:
# ./model, ./site, dot and drawio from PATH; config file sysml-publish.toml (CFG-1..CFG-7)
```

## 2. Building, running, testing

```sh
bundle install              # the gems, into vendor/bundle
bin/sysml-publish -api localhost:50051   # ./model -> ./site, parsed by the service
bin/sysml-publish -api local             # or: the tool starts and stops its own
bundle exec rake test       # spawns a sysml-grpc, runs the fixtures through it
```

- **A sysml-grpc service is needed to run and to test.** `-api local`
  starts one of the run's own — from `PATH` or built from the OpenSysML
  checkout (`../sysmlv2/OpenSysML`) — and stops it after; `service.rb` is
  that logic, shared with the tests. Or start one yourself
  (`go run ./cmd/sysml-grpc` in the OpenSysML checkout serves gRPC,
  gRPC-Web and Connect on `localhost:50051`, or
  `sysml-grpc -port 0 -report-address -health-port 0` to let the kernel
  choose a port and print it) and name it with `-api`. The tests get theirs
  from `test/servicetest.rb` and skip when it cannot be obtained. A service
  that cannot be reached, started, or lacks a capability the tool needs, is
  a runtime failure (ER-1), never a usage error.
- **`bin/sysml-publish` is the launcher**: it puts `lib/` on Ruby's load
  path and calls `SysmlPublisher::CLI.run`. There is no build step and no
  install step; the gems must be installed once with `bundle install`.
- **Ruby 3.4+.** The gems are pinned in `Gemfile.lock`; `google-protobuf`
  is pinned exactly (`4.32.1`) — the gRPC runtime and the protobuf runtime
  must agree, and a newer protobuf has broken grpc before.
- **Offline**: once `vendor/bundle` is filled, everything but the tests
  runs offline. The tests additionally need a sysml-grpc to dial.
- `site/` (the default `-out`), `*.api.json` dumps and `*~` backups are
  build output or scratch, ignored by `.gitignore`.

## 3. Layout

```
bin/sysml-publish           the launcher (load path + CLI.run)
lib/sysml_publisher/
  cli.rb                    CLI: flags, wiring, messages, exit codes
  config.rb                 the config file: keys, strictness, precedence (CFG-1..CFG-7)
  toml.rb                   the TOML reader for it (the strict subset the file may use)
  log.rb                    the structured logger: text and JSON formatters
  errors.rb                 Error, UsageError, DiagnosticsError
  model_folder.rb           reads the files' text, dials the Service, splits diagnostics
  client.rb                 the six RPCs the tool needs, shaped for the read layer
  grpc/                     the generated protobuf/gRPC stubs (sysml_pb.rb, sysml_services_pb.rb)
  model.rb                  the read layer over the parsed model (the sysml package's role)
  tree.rb                   which elements get pages, inheritance, names, paths (PG-*, PT-*)
  icon.rb                   sidebar icons from @Publisher metadata (SB-7, SB-8)
  render.rb                 convert representations per page with Asciidoctor, titles,
                            Asciidoctor's messages as log records, warning locations
  site.rb                   lay a render result out as HTML files (page.html.erb), write;
                            the site manifest site.json (PT-7)
  serve.rb                  the live preview: publish once, serve the site folder on a
                            port (WEBrick), republish when the model changes (CLI-11)
  views.rb                  render views for sysml-view through the Service
  service.rb                starts a local sysml-grpc (the CLI's -api local; the tests)
  macros.rb                 requires every macro; the sysml-* macro names as constants
  macros/                   one file per macro; names.rb (element lookup), kinds.rb,
                            metadata.rb (metadata index), req_index.rb (requirement
                            satisfies and derivations, MC-28..MC-32)
  templates/page.html.erb   the page template (ERB)
  assets/                   asciidoctor.css (Asciidoctor default, MIT), layout.css,
                            sort.js (table sorting in the browser, SB-4),
                            sidebar.js (sidebar resizing, SB-5; collapsible
                            branches remembered, SB-6),
                            mermaid.min.js (Mermaid 12, MIT; MC-25; written with the site
                            only when a page shows a figure),
                            material-icons.woff2 + .LICENSE (Material Icons, Apache 2.0;
                            SB-7; written only when a page shows an icon in it),
                            material-symbols.woff2 + .LICENSE (Material Symbols Outlined,
                            Apache 2.0; SB-8; written only when a page shows one of its
                            icons),
  material-icons.txt        Material Icons' ligature names (checked, SB-7)
  material-symbols.txt      Material Symbols' own ligature table (checked, SB-8)
test/                       Minitest, one file per module, real stack (§8)
lib/sysml_publisher/*.rb    one file per module, its test beside it in test/
model/                      the user's model (default input);
                            libraries/Adoc.sysml the #adoc documentation
                            library (PG-7, §13 20)
testdata/<case>/            fixture models, one folder per test case, shared with the
                            old Go suite
docs/macros.adoc            user reference for the macros
docs/example/               generated site of the multi-file UAV model in model/, linked from README.md
requirements.org            requirements, decisions, open questions
PLAN.md                     the plans in progress: the VS Code extension, the WASM spikes
editors/vscode/             the VS Code extension: the WASM engine, the preview
                            panel, the diagnostics, its tests (§5.6, EX-1..6)
```

## 4. Pipeline

```
 model/*.sysml, *.kerml ── read as text ──▶ sysml-grpc  (DS-1)
        │  ModelFolder#load: dial + ParseSources (documents named by path;
        │                                     .kerml documents carry LanguageKerML)
        ▼                            the model is parsed and held by the service
        │  capabilities checked once: parse_sources, query, element_properties,
        │  render_view, render_view_form, evaluate_subject (ER-1 when missing)
        │  diagnostics: errors stop the run (ER-2); Query(all elements)
        │  -> ElementCount, Tops, own ids              (the client kept open)
        ▼
 Model { files, warnings, tops; query, props, evaluate }             (DS-4)
        │  Tree.build(model:)
        │    Query TextualRepresentation -> AsciiDoc ones, their owners documented
        │    Query Usage/Definition -> generals walk -> inherited representations
        │    owner chains up to the tops -> ancestors; ownedMember order
        ▼
 Tree::Tree { root, pages (pre-order), by_id, model, warnings }
        │  Render.tree(t, options{logger:, pages:, views:})
        ▼
 one Asciidoctor conversion per page's representation + macros.register(adreg, model:, pages:, warn)
   pass 1: convert every page's representations (per page — MC-3)
   pass 2: assign page titles per sibling group (PG-8, PG-9)
        ▼
 Render::Result { tree, pages map[node] -> Page{title, own, inherited}, warnings }
        │  Site.render(tree:, logger:, views:, options:)   = Render.tree + Site.new
        ▼
   execute page.html.erb for every page + landing page, add assets + marker
   build site.json, the manifest a host syncs an editor with (PT-7)
        ▼
 Site::S { files map[path] -> bytes, warnings, macro_warnings }
        │  Site::S#write            replaces the out folder only if it carries .sysml-publish
        ▼
 site/…/index.html, site/assets/*.css, site/.sysml-publish
```

Everything is in memory until `S#write`; a failing run writes nothing.

## 5. Modules

### 5.1 `model_folder`, `client`, `model`

`model_folder.rb` reads the files' text, hands the model to the Service, and
splits the diagnostics; `model.rb` reads the parsed model. `ModelFolder`'s
load method walks the folder for `*.sysml`/`*.kerml` (sorted, so runs are
deterministic; hidden files and folders skipped, DS-2), reads them, and
sends them to the service at `api:` as the documents of one `ParseSources`,
each named by its path (`.kerml` documents carry `LanguageKerML`), so
cross-file references resolve (DS-2). It checks the service's capabilities
once before parsing (`parse_sources`, `query`, `element_properties`,
`render_view`, `render_view_form`, `evaluate_subject` — a service without
the last two would silently change `sysml-value`'s and `sysml-view`'s
answers), fails ER-1 with the address when it cannot reach the service or a
capability is missing, and, when the preflight passes, logs a DEBUG
`service ready` record with the address, the service's version and the
capabilities it answered (ER-1), so the log pins what served the run. It
splits diagnostics into errors (raised as
`DiagnosticsError`) and warnings, and queries every element once
(`read_index`): the element count, `tops` (top-level elements, file order)
and the model's own ids (`contains?`). The tool holds no parsed model: the
service does (DS-1); what the tool keeps is the hash, the diagnostics, and,
later, each rendering's working set (representations, read properties, the
macros' indexes).

- **Reading (DS-4)**: no whole-model export. `query` selects elements
  (OpenSysML's SysML v2 API query; one value per property, so never read a
  multi-valued property through it — §13). `props(id, *names)` reads one
  element's metamodel properties through `ElementProperties` (the API's
  get-element), by form id (`M__pd`), qualified name or positional id
  (`M::@2`); values are cached per element and property, the entry shared
  by every name it was asked by. `Ref` (a `Data` object: `id`,
  `qualified_name`, `metaclass`) is an element reference; `Ref#name` is the
  unquoted last segment.
- **client.rb** is the tool's client of the service: the six RPCs the tool
  needs (dial, capabilities, ParseSources, Query, ElementProperties,
  Evaluate, RenderView), shaped for the read layer, each with a deadline.
  The generated stubs (`grpc/`) stay generic; OpenSysML's wire quirks are
  handled here (§13). Not safe for concurrent use (the property cache).
- **Element facts** (`model.rb`), for any element, page or not: `name`
  (derived: redefinitions borrow names), `short_name`, `qualified_name`
  (positional name `M::@2` for an unnamed element, counted in the owner's
  `ownedMember`), `owner`, `members`, `types`, `docs`, `representations`,
  `generals` (all owned specializations), `specializes` (transitive typing,
  subclassification or subsetting over `generals`; `sysml-member-list`),
  `redefined`. `generals` of a library element are none and unread (§13,
  13).
- **Metadata** (`metadata` on the model, and the macros' own `Metadata`
  index): what the element's own usage of a metadata def binds, by
  attribute name — value text and whether it is a string literal. Inherited
  annotations are not included by the service (§13, 20), so the tree
  resolves them over `generals`.
- `stats` counts queries, element reads and cache hits; the CLI logs them
  with the page tree record and, as the run's totals, on the final `site
  published` record. The model carries the run's logger when it was
  given one, and logs any read, evaluation or query that took 100 ms or
  longer as a DEBUG record (`slow read`, `slow evaluate`, `slow query`),
  with the element, the properties or the expression, and the duration
  (CLI-6); without a logger it is silent.
- The model (and its client) stays open after a successful load for
  `props`, `query`, `evaluate(subject, expression)` and `render_view`; the
  caller must `close` it. Test helper convention: `t.cleanup { model.close }`.

### 5.2 `tree` and `icon`

`Tree.build(model:)` reads the model and writes nothing; this is where the
requirements about *which* pages exist live. It starts from a query (DS-4)
and reads only the elements that get pages and their surroundings.

- **Representations**: one Query for `TextualRepresentation`; those whose
  `language` is `adoc`/`asciidoc` (case-insensitive) are grouped by owner,
  and their owners are documented. Others → warning (PG-4).
- **Inheritance** (PG-7): one Query for `Usage`/`Definition`; for each, a
  BFS over `Model#generals` (every owned specialization: typing,
  subclassification, subsetting, redefinition, reference subsetting, plus
  the derived `type` answer, which carries the specializations semantic
  metadata implies — `#adoc`'s base, SysML v2 §7.27 — since the implied
  relationship exports nowhere, §13, 20) collects the representations of
  reached elements, nearest first, each once, cycle-safe (OpenSysML
  rejects specialization cycles anyway). No
  query asks "what specializes X" across subsetting (§13, 2), hence the
  walk.
- **Pages**: documented elements and their owners up to the tops are kept
  (PG-1, PG-6); the tree is laid out from `model.tops` over `ownedMember`,
  in declaration order; anything not kept is pruned (PT-4).
- **Names**: `Model#name` (derived `name`: redefinitions borrow names),
  else `Unnamed` (`UnnamedName`, with the unnamed flag set).
- **Paths**: `dir` is the slash path of folder segments (PT-1). Segments
  are made filesystem-safe (`Tree.escape_segment`); unnamed siblings
  become `unnamed-N` (PT-6); clashes (case-insensitive) get `-2`, `-3`.
- **Icons** (`icon.rb`, SB-7, SB-8): each page's `icon` is the one its
  nearest `@Publisher` annotation asks for — its own, else the nearest
  over `generals`, breadth first (PG-7's walk) — read with the model's
  metadata read, once per element. `icon` is checked against the ligature
  names of the font `icon_font_family` names when the site ships that font
  (`material-icons.txt` for Material Icons, the default;
  `material-symbols.txt`, the font's own ligature table, for Material
  Symbols Outlined); a family the site does not ship is the model's own
  and its names are unchecked. `icon_color` and the family must match the
  grammar the site writes into a style attribute (`css_color`,
  `css_font_family`), so model text cannot leave the declaration. An
  unusable value warns once per annotated element, naming it
  (`FALLBACK_ICON` for an icon, the sidebar's colour, the default font),
  never failing the build (MC-19).
- `Tree.href(from, to)` is the one relative-link function (shortest path,
  segments URL-escaped, `+` as `%2B`). `Tree#href(from_id, to_id)` is the
  same by element id, `ok` false when either has no page: it makes the
  tree the macros' `pages`.

Three names, kept apart: `Node#name` is the element's **name** (`Unnamed`
when it has none); `Node#qualified_name` is the **qualified name**, or the
positional name `M::@2` for an unnamed element, and is what messages and
`evaluate` use; the **page title** is decided later in `render`/`site`
(PG-8) and is not stored on the node.

### 5.3 `render` and `site`

Rendering is split from output so another output (Confluence, say) can
take the same converted pages: `render.rb` converts and titles,
`site.rb` writes HTML files.

`Render.tree(t, options{logger:, pages:, views:})`:

- creates the Asciidoctor extension registry for the run and registers
  the macros on it (`Macros.register(adreg, model:, pages:, warn:)`), with
  `options.pages` deciding their links between pages (MC-18; nil: the
  tree's relative links, `Tree#href`). An output whose pages are not the
  site's folders passes its own. `options.views` sets the view renderer
  (`registry.set_views`; nil: every `sysml-view` fails). A `views` that
  also answers `render_with` renders the renderer the macro names (`dot`,
  `mermaid`, `plantuml`, `d2`, `drawio`); another host renders the default
  `dot` only, and a named renderer fails rather than quietly writing
  `dot` (MC-21).
- **Pass 1**: each page converts each of its representations with the
  document attribute `sysml-element` set to the page's element id
  (`Macros::AttrElement`; MC-5). The first representation (page order:
  own, then inherited) with an AsciiDoc header (`= Title`) supplies the
  page title; later ones are converted with `showtitle` so their titles
  stay visible (PG-10). Only a header title counts — Asciidoctor's
  doctitle would fall back to the first section. The body Asciidoctor
  loads is the model's text with a blank line inserted after the
  document title when content follows it directly (PG-11); `Sources`
  maps the moved lines back for the warnings.
- **Pass 2** (`assign_titles`): per sibling group — document title, else
  `untitled-N`; empty ancestor pages use the element name; duplicates get
  `-N` (PG-8, PG-9). A title has an HTML form (heading, keeps inline
  markup) and a text form (tab and sidebar).
- returns `Result{tree, pages, warnings}`: a `Page{title, own,
  inherited}` (HTML fragments) for every page of `tree.pages`, none for
  the root; `warnings` as `Macros::Warning`s, location filled.

`Site.render(tree:, logger:, views:, options:)` is `Render.tree` then
`Site.new`; it is what the CLI calls. `Site.new(result, options{title:,
base_url:})` lays the result out: `page.html.erb` for every page and the
landing page, with the sidebar built from the tree, the stylesheets and
the marker. `options.title` is the site's title (CFG-4; default
`LandingTitle`), `options.base_url` gives every page a canonical link
(CFG-5; the pages' links stay relative). Asciidoctor output is trusted
HTML; every other field the template receives arrives HTML-escaped from
the layout, and the ERB escapes again — no model text reaches the page
unescaped.

- **The site manifest** (`site.json`, PT-7): every layout also builds it,
  and `S#write` writes it beside the marker. `Render.tree` fills
  `Result#locations` — for every page, the model location (`[file, line]`)
  of its first representation (own first, then inherited, PG-2's order),
  from the same `Sources` machinery that places macro warnings (MC-19),
  cached per representation id so pages that share one locate it once;
  an empty ancestor page (PG-6) has none. The manifest lists the landing
  page and one entry per page in tree order — `element` (qualified or
  positional name), `name`, `href` (the page's URL path from the site
  root, its segments escaped as the pages' links escape theirs) and
  `file`/`line` when located — for a host that syncs an editor with the
  preview: a live preview in an editor reads it after every `site
  published` record, never caches.

- A sidebar item shows its page's icon before the title (SB-7, SB-8): a
  span of class `icon icon-font` for Material Icons or another font the
  model named, `icon icon-symbols` for Material Symbols, or
  `icon icon-fallback` for the fallback glyph, `aria-hidden` because the
  title follows. The font family and colour the model named go in a
  `style` attribute built from the tree's checked values; a family the
  site ships is left to the stylesheet's class. Each icon font with its
  licence text is written with the site only when a page shows an icon in
  it, as `mermaid.min.js` is with a figure (MC-25).
- `S#write` refuses to replace a non-empty folder without the
  `.sysml-publish` marker (`check_replaceable`), then clears the folder's
  contents and writes (CLI-4). The folder itself is kept, not removed: a
  mount point (a site folder bind-mounted into a container) cannot be
  unlinked, and the operator's permissions on the folder survive a run.
  Not atomic: a crash mid-write leaves a partial site (still marked, so
  the next run replaces it).
- Macro warnings arrive as `Macros::Warning{page, macro, message,
  location}` and are kept once per (page, macro) in `Result#warnings`
  (MC-7); `S#warnings` are their lines,
  `<file>:<line>: <page>: <macro>: <message>`, and `S#macro_warnings`
  are the same warnings with their fields kept apart. The CLI logs them
  as structured records (CLI-6): `msg` the message, with `page`, `macro`
  and `location` when known. Deduplication is by those
  fields, never by the text, so rewording a message cannot change it
  (`TestWarningsOncePerPageAndMacro` in the old Go suite; the Ruby suite
  pins the same rule).
- **Asciidoctor's messages** (CLI-6): without a handler, Asciidoctor logs
  through its own logger. `Render.tree` installs `AsciidocLog` — a
  `Logger` subclass routing in `#add` (Ruby 3.4's `Logger.new(IO::NULL)`
  leaves `@logdev` nil, so a device-level trick drops every record): the
  record goes to `options.logger` at the message's severity, as
  `msg="asciidoc: <message>"` with `element` (the page's element) and
  `location` (`Sources#line_of`: the body line Asciidoctor reports, turned
  into the model's file:line; Asciidoctor counts the body's leading blank
  lines, which OpenSysML keeps). An inherited representation's message is
  logged on each page that shows it. They are not `Result#warnings`.
- **Source locations** (`Sources` in `render.rb`, MC-19): the model gives
  no source positions (§13, 15), so the renderer fills `Warning#location`
  itself. Macros warn while a representation is converted; `Sources` finds
  that representation's body in the model files by its text (lines
  compared without surrounding whitespace, since OpenSysML strips the
  indentation, and only between `/*` and `*/`, so a `//` note quoting a
  macro is not taken for it), then the first body line holding the macro's
  name and target. A macro not in the body (one in a doc `sysml-doc`
  inserted) gets the body's first line; a body not found, no location.
  Identical bodies in two places are located at the first.

### 5.4 `Macros` (`macros.rb`, `macros/`)

**Usable from other Ruby programs.** The module requires nothing of this
tool's modules beyond the read layer, and its API names no internal class:

- `Macros.register(ad_registry, model:, pages:, warn:)` adds every macro
  in one Asciidoctor group named `:sysml` (MC-4) — the group is what
  survives Asciidoctor's per-document registry reset; a macro registered
  directly on the registry vanishes from the second document on.
- `Macros::Registry#inline(name, ...) { |call| ... }` and
  `Registry#block(...)` add a macro of the caller's own (MC-20), each in
  its own group, through the same path as the built-ins, so failures
  become placeholders and warnings. The block gets a `Call` (below);
  `Values.format_value` is the built-ins' value formatting.
- `Registry#set_views(v)` sets the view renderer (MC-21); `v` answers
  `render(qualified_name)` and optionally `render_with(renderer)`.
- `Pages` is the host's say on links: `href(from_id, to_id) -> [href, ok]`.
  `Tree::Tree` implements it for this tool; nil links nothing.
- `Macros::AttrElement` (`sysml-element`) is the document attribute a host
  sets when converting for an element; `Macros::AttrLink` (`sysml-link`)
  marks every page link for the output's converter.
- `Warning{page, macro, message, location}`: `page` is the page element's
  qualified (or positional) name. `Warning#to_s` builds the reported line,
  and the renderer deduplicates on (page, macro) (MC-7).

`test/example_test.rb` is the outside caller's view: it loads a fixture
model through `ModelFolder`, registers with a map as `Pages` and converts,
importing only public names. Shared machinery in `macros/macros.rb`:

- `Call`: `page` (the page's element, the link origin and the warnings'
  page), `element` (the element whose context the macro runs in, the
  no-target default and the base of relative names), `target` (unescaped),
  `attrs`, `macro` (as written, for warnings), and the helpers
  `model`, `warn`, `resolve` (`Names::Index`), `name_target`, `evaluate`,
  `link_to`. This is public API: changing `Call` or these methods breaks
  other programs' macros.
- `page_element(parent, e)`: the element whose context a macro runs in
  (MC-2, MC-5) — the nearest `sysml-element` attribute up the parent
  chain (a rep item's, a `sysml-doc`'s or a `sysml-rep`'s node, MC-10,
  MC-16, MC-27, MC-33), else the document attribute. A macro's no-target
  default and relative names are read from it; it need not have a page.
  A missing attribute or an id the model lacks is a renderer bug and
  raises.
- `page_of(parent, e)`: the page's element, the document's
  `sysml-element` only. A macro's links lead from it (MC-18) and its
  warnings name it (MC-7, MC-19), wherever in model text the macro runs.
- **Env** is what the macros of one rendering share — the rendering's
  context, the model, the host's `pages`, the name index, the metadata
  index and the lazily built kind index and connection index (the
  whole-model reverse index of ports to connections, `sysml-ifaces`,
  MC-23). Macros read the model only through `Model` (`props`, `query`,
  the element facts, `evaluate`), never a raw element map, and never
  through the page tree.
- **Links (MC-18)**: `Env#link_to(parent, from, to, text)` builds an
  Asciidoctor anchor node carrying `AttrLink` (`sysml-link`, the target
  element's id), converted at once by the document's converter: html5
  writes it as `<a href>`, and a converter for another output recognises
  `AttrLink` on `inline_anchor` and writes its own link (a wiki's
  `<page-link>`, Confluence's `<ac:link>`). Never write `<a href>` in a
  macro's converted output; the exception is a figure's Mermaid source,
  whose labels carry the link as HTML for mermaid's browser rendering to
  make clickable (`securityLevel: loose` in the figure's frontmatter;
  mermaid takes no click on a subgraph). `sysml-view` follows the same
  rule for pictures (MC-21): an image block carrying `AttrView`, never
  SVG or `<img>` markup in a pass block.
- **Failing macros (MC-19)**: an error raised from a macro body is the
  macro failing: it is reported as `Warning{page, macro, message}` and a
  placeholder takes the macro's place (`<span class="sysml-failed">`
  inline, `<div class="sysml-failed">` for a block macro), showing the
  macro and the message, escaped. So a body raises errors that say what
  is wrong, never `"<macro> on the page of …"`. Only a cancelled
  conversion re-raises.
- **Inline targets**: Asciidoctor's inline forms take a target always
  (long) or never (short); the target stops at a space.
  `optional_target_rx(name)` and `value_macro_rx` set the macro's
  `regexp` option: an optional or required target that may contain quoted
  segments with spaces. Targets arrive HTML-escaped (`<` as `&lt;`), so
  they are `CGI.unescapeHTML`ed first.
- `Names::Index#resolve(name, element, accept)` (`macros/names.rb`): the
  one element lookup (MC-15), used by `sysml-member-list`,
  `sysml-value-table` and the metadata tables. It walks names segment by
  segment over `ownedMember` (`props`), so every segment may be a name or
  a short name: from the top-level elements, then from the macro's
  context element and each owner outward, then library qualified names,
  then a plain name or short name only one model element has (`query`,
  cached per name). `accept` narrows the candidates (metadata defs
  only); an unknown name raises `Names::UnknownNameError`, which a macro
  catches to fail (MC-19) or to try another reading.
- `Metadata::Index` (`macros/metadata.rb`): metadata defs (by
  `Names::Index`), an element's usages of one, an element's attributes
  (own, then those over `generals` nearest first; a redefinition folded
  transitively, so a `:>>` chain leaves one row; the walk stops at
  standard-library elements, §13, 13) and an attribute's value
  expression (bound, else the def's, following redefinitions).
  `value_text` writes an expression back from its parts (literals,
  enumeration literals as `Level::low`, operators), since the model gives
  no source text (§13); anything else shows as its metaclass.
- `passthrough(html)`: wraps finished HTML in `+++…+++` for places where
  AsciiDoc substitutions would otherwise run over model text (list items,
  table cells). `Macros.escape` is `CGI.escapeHTML`.
- `filter_judge` (`macros/member_list.rb`) is the `filter` attribute of
  `sysml-member-list` (MC-12) and `sysml-value-table` (MC-34): a SysML v2
  element-filter expression judged per element as `expose` judges one —
  `Model#evaluate` with the element as the subject, the service running
  the same code a filter condition runs, so `@T` is answered by
  conformance. An element the expression rejects is dropped; one it
  cannot judge, or that answers something else than a boolean, is kept
  and the macro warns once; the warning's noun is the caller's ("list
  item", "table row"). The verdicts are memoized per (element,
  expression), page-independent like a view's rendering (MC-3).
- `rep_items` (`macros/rep.rb`) is the list macros' `rep` attribute
  (MC-33): the language whose representation each item is built from,
  own representations first, else the nearest inherited over `generals`
  breadth first (PG-7's walk). When the text came from the element's
  representation, the item's node carries the element's id as
  `sysml-element`, so the macros in the body describe the element the
  item is of — the usage, when the representation is inherited (MC-16).
  A body whose first non-blank line is an AsciiDoc header (`= T`) is
  split there: the header's title is the item's text and the content
  after it is parsed into the item as its attached blocks; a body without
  a header gives the item the `{empty}` text and the whole body.

The macros, one file each in `macros/`:

| Macro | Form | Notes |
|---|---|---|
| `sysml-name:[<element>]` | inline | escaped text, linked to the element's page if it has one and it is not this page (MC-18); no target: the context element (MC-2); target resolved by MC-15; `[<element>::]@<metadata>[::<attribute>]` gives the metadata def's or attribute's name |
| `sysml-rep:[<element>][<language>]` | inline | body of the element's representation in that language (case-insensitive, several joined): its own, or, when it owns none in it, the nearest inherited; read as inline AsciiDoc (`subs=normal`); the node carries the element's id as `sysml-element` (MC-16) |
| `sysml-rep::[<element>][<language>]` | block | the same representations, each body parsed as AsciiDoc (`ParseContent`) into one open block; the block carries the element's id (MC-27) |
| `sysml-short-name:[<element>]` | inline | empty when none; linked as `sysml-name` |
| `sysml-qualified-name:[<element>]` | inline | positional name for unnamed; linked as `sysml-name` |
| `sysml-doc::[<element>][]` | block | each `doc` parsed as AsciiDoc into an open block; the block carries the element's id (MC-10) |
| `sysml-member-list::[<element>][]` | block | ulist of the element's owned members minus annotations and multiplicities; links to members that have pages; `filter=<expression>` (also the second positional, after `rep`) judged per member as `expose` judges one; a kind name is no target (fails, says to write `filter="@SysML::<kind>"`); `rep` (first positional, MC-33) |
| `sysml-iface-ends::[<element>][]` | block | ulist of owned ends (`isEnd`): the connected feature from its reference subsetting (a chaining path), segments linked; the end named `source` first; `depth` (second positional): last n segments of the path, `all` the whole path; `name` (default `short`) |
| `sysml-ifaces::[<element>][]` | block | ulist of the connections the target's owned `PortUsage` members are on: one item per connection, its name linked, ` -> `, then the distinct other ends' parts, linked; no ports or none referenced: line dropped; a target that is not a part fails |
| `sysml-fig::[<element>][]` | block | a figure of the target as Mermaid (MC-25), drawn in the browser by the site's mermaid.js; an interface's ends' common ancestor as the frame, or a part with its owned ports and the connections they are on; links in labels' HTML; no target: the context element |
| `sysml-metadata-table::<def>[]` | block | table per MetadataUsage; bound value, else def value, else "(no value)" |
| `sysml-value-table::[<element>][filter=<expression>]` | block | table of the element's attributes, own first then inherited nearest-first; values evaluated with the element as subject, shown as `sysml-value` shows one; names link to their pages; no rows → line dropped |
| `sysml-view::[<view>][renderer=<renderer>]` | block | the host renders the view by qualified name; `renderer` (`dot` default, `mermaid`, `plantuml`, `d2`, `drawio`, MC-21): `dot` → image block, `drawio` → image block drawn by draw.io's export (`-drawio`), its source listing when the machine has none, `mermaid` → a `<pre class="mermaid">` pass, `plantuml` and `d2` → source listing; a table view → table, `dot` only; no target: the context element, must be a view |
| `sysml-value:<feature>[]` | inline | target must be a feature reference, not an expression, or a metadata attribute reference; evaluated with the context element as subject; units formatted; composite → `[composite]` + warning |
| `sysml-derived-from::[<element>][]` | block | ulist of the requirements the target derives from (derivation connections' source ends), linked; empty → line dropped; a non-requirement target fails (MC-28); `rep` (first positional, MC-33) |
| `sysml-derives::[<element>][]` | block | ulist of the requirements derived from the target; empty → line dropped; a non-requirement target fails (MC-29); `rep` |
| `sysml-satisfied-by::[<element>][]` | block | ulist of each satisfy's `satisfyingFeature`, else its owner, deduped, linked; empty → line dropped; a non-requirement target fails (MC-30); `rep` |
| `sysml-satisfies::[<element>][]` | block | ulist of the requirements whose satisfy's satisfier-or-owner is the target (MC-30's reverse), linked, each followed by the requirement's doc (`doc=false` or the second positional `false` leaves it off); empty → line dropped; `rep` overrides `doc` |
| `sysml-assumptions::[<element>][]` | block | ulist of the target's `assume constraint` members, each `name: doc`; no items → line dropped; a non-requirement target fails (MC-31); `rep` |
| `sysml-catalog::[]` | block | on a view's page, a table of the elements the view exposes that carry the view's filter metadata: a Name column and one per metadata attribute |

Failure policy (MC-19): a macro that cannot do what the user wrote leaves
a placeholder and a warning, and the run succeeds; there is no flag to
turn warnings into a failing exit code. Only a cancelled conversion
re-raises.

### 5.5 `cli.rb`

`CLI.run(argv:, stderr:, stdout:)` answers the exit code, tested against
fixtures into temp folders.

- **Config file (CFG-1..CFG-7, `config.rb`)**: an optional TOML file,
  `sysml-publish.toml` in the working directory or the `-config` path
  (which must exist). Keys are strict: `[source] dir` (the model folder,
  CLI-2) and `[source] api` (the Service's address, CLI-9), and
  `[site] dir` (the site folder, CLI-3), `title` (CFG-4) and `baseURL`
  (CFG-5), and `[macros] file` (the Ruby files of the user's own macros,
  CLI-10 — the only key whose value may be an array of strings,
  CFG-7); anything else is a usage error naming the key (`toml.rb`
  parses, `config.rb` checks). `baseURL` must be absolute; set to `""` it
  is still set, and still an error. A flag the user gave wins over the
  file, the file over the flag defaults. A config problem is a usage
  error (exit 2), logged once, before anything loads.
- **Service address (CLI-9)**: `-api ADDR`, config `[source] api`; the
  flag wins over the file (CFG-3). Neither given → usage error (exit 2)
  that says to start a `sysml-grpc` and name it. The address `local`
  names no service: the run starts one of its own (`Service.start`, from
  `PATH` or built from the checkout), uses it and stops it after;
  starting one that cannot be started is a failure (ER-1) saying why.
- **The user's macros (CLI-10, MC-35)**: `-macros FILE`, repeatable (the
  config file's list when no flag was given). Each file must exist
  (usage error, exit 2, when one does not) and is evaluated once per
  run, with the macros' registry as its context (`Macros.load_file`), so
  it registers macros of its own with `Registry#inline`/`#block` — any
  name but a built-in's (MC-35). An error a file raises while it is
  evaluated fails the run (exit 1), naming the file.
- **Logging (CLI-6)**: every message is a structured record on stderr
  (`log.rb`): text without timestamps by default, JSON with
  `-log-format json`; `-v` enables debug records with a `duration` for
  each stage and each page. The record shape, field vocabulary and its
  known gaps are §10's observability review. Model errors are logged one
  record each
  (`msg="model error" diagnostic=...`). Every error is logged exactly
  once, in `run`; the packages raise, never log.
- **Views (MC-21, CLI-8)**: `publish` gives `Site.render` a
  `Views::InProcess` with the loaded model and the `-dot` and `-drawio`
  commands. A view is rendered in process in the renderer named; a missing
  program is no usage error, and only a `dot` view's `sysml-view` macro
  fails without `dot` (a table and the other renderers need no program). A
  `drawio` view is an image where draw.io's export runs (`-x -f svg` over
  temp files, like the dot path's `dot -Tsvg`), its source listing where
  the machine has none.
- **Live preview (CLI-11)**: `-serve PORT` publishes once through the
  same pipeline, serves the site folder on PORT with WEBrick, and
  republishes whenever the watcher sees a model file change — the walk
  ModelFolder reads (CLI-2), snapshot by mtime and size, polled every
  two seconds, so no inotify. A failed republish keeps the published
  site and warns (MC-19's spirit); only a first publish that fails fails
  the run. With no `baseURL` in the config, the pages' canonical links
  default to `http://localhost:PORT/` — the preview being served (CFG-5's
  link, a file-set baseURL still wins). While the server runs it owns
  INT and TERM: stopping it is a
  normal stop (exit 0, the site published), not an interrupted run
  (CLI-7's 130); a Ctrl-C that lands during a publish still raises
  Interrupt. WEBrick is a Gemfile gem, not in Ruby 3.4's bundled set.
- **Cancellation (CLI-7)**: the CLI traps `INT` and `TERM` (restoring the
  default in an `ensure`), raising out of the run; an interrupted run
  writes nothing and exits 130.
- Exit codes: 0 ok, 1 failure, 2 usage error, 130 interrupted.

### 5.6 `editors/vscode` (the VS Code extension, EX-1..6)

A TypeScript extension around the same pipeline (its own npm project;
`npm test` runs it, `npm run build` bundles it — PLAN.md holds the
plan). Since December 2026 the engine is **in-process WASM Ruby** (the
spawn-the-launcher engine is gone): `npm run assets` assembles the
Ruby side into `ruby/` — the npm package's own `ruby+stdlib.wasm`
(matched ABI, the `js` gem included), the pure-Ruby gems (asciidoctor,
connectrpc) from the repo's `vendor/bundle`, the tool's `lib/` — and
the packaged `.vsix` carries it (EX-5: no Ruby, gems or launcher on the
machine; the sysml-grpc is the extension's own — started and stopped
with the preview, from the binary `sysml-preview.sysmlGrpcPath`
names, the API setting gone).
What is worth knowing to change it:

- **The pipeline** (`src/pipeline.ts`): `start` resolves the settings
  (sysmlGrpcPath, modelDir — the model folder, default the workspace
  folder itself; macrosDir, port — port 0 means the kernel picks, so
  CLI-11's port-0 refusal stays; verbose), starts the service (`src/service.ts`:
  the Ruby `Service.serve`'s shape — spawn with `-port 0
  -report-address -health-port 0`, the first stdout line is the
  address, TERM then KILL on stop), preflights it with plain
  `node:http` (any HTTP answer counts; a dead address fails as a
  message), serves the site folder (`src/serve.ts`), boots the VM, and
  publishes. The extension's own acts join the records through the
  same shape (`emit`: `service started`/`service stopped`, `preview
  failed`; EX-8): a consumer of the stream sees the service boundary,
  and a service that died between publishes is reported with its own
  last words (the tail `SysmlService.logTail` keeps). The views
  render in the engine where they need no program (EX-9): the driver
  passes a `Views::InProcess` whose procs are `SysmlPreview::Bridge`
  — mermaid, plantuml and d2 are the service's RenderView answers,
  the page's mermaid.js drawing the mermaid rendering; dot and drawio
  are posts to the renderer bridge (`src/rendererBridge.ts`), the
  host's loopback HTTP server that runs their programs, the programs
  the `dotPath` and `drawioPath` settings name (EX-10, the CLI's
  `-dot`/`-drawio`). `ruby/bridge.rb` is the client, riding the same
  fetch transport the ConnectClient dials the service through; a dot
  that cannot run or fails fails its macro, a drawio that cannot run
  or fails is its source (MC-21).
  The model watcher polls every 2 s — the same mtime+size
  snapshot rules the CLI's watcher runs, with the baseline taken
  before the first publish (a file written during it is a change, not
  an absorbed one) and the trigger named in a DEBUG `republish
  trigger` record (EX-8) — and republishes; the start's steps carry
  their durations (`server started`, `engine booted`, DEBUG) and
  `preview stopped` carries the session's totals (EX-8); the CLI-11
  rules live in the Ruby driver (`ruby/pipeline.rb`), which also keeps
  the CLI-6 record vocabulary, so `src/log.ts`, the panel and the
  diagnostics are the same code for a spawned run's output and the
  engine's. The driver loads the workspace's plugins every publish
  (EX-7): every .rb under the `macrosDir`, sorted, through
  `Macros.load_file` — so a plugin change needs no restart; each
  publish logs a `macros loaded` record with the count. The
  manager re-preflights the service before every republish: see the
  fetch-crash lesson below.
- **The VM** (`src/wasm.ts`): one `RubyVM` per start (a settings
  change is a restart), driven by `evalAsync` — one call per publish.
  The workspace folder is preopened at `/workspace` and the extension's
  `ruby/` at `/app` (the driver's load paths); settings travel by ENV.
  **The records reach the manager through a records file**: Node's WASI
  takes fd numbers as stdout, so the driver's stdout goes to a temp
  file the manager tails. A `consolePrinter` overlay was tried first
  and cannot work — Ruby writes to its stdio during boot, before the
  overlay can learn the instance's memory, and the host dies on the
  first write.
- **The extension host's `fetch` is Electron's**, and its proxy
  handling **ends the host on a refused connection** (found when the
  integration test probed a just-closed server; a `beforeExit` check
  proved it was not a drained loop). Two guards came out of it: the
  service preflights use plain `node:http`, and the manager re-preflights
  before every republish, so the Ruby transport's fetch only ever
  dials an address something answers (a service that dies mid-run
  fails the attempt as a `republishing failed` record). If the
  transport must fetch beyond that, keep the same rule.
- **The manifest** (`src/manifest.ts`): `site.json` (PT-7) read fresh
  on every resolve; `siteConfigFor` reads the config file's `[site]`
  dir and title (the `[source] dir` is the `modelDir` setting, not
  read from the file). `resolvePage` is the sync rule of EX-2; a
  page's entry carries its first representation's location, so pages
  that show one inherited representation share it and the tree's
  first entry wins.
- **The panel** (`src/panel.ts`): a webview whose content is one
  iframe on the served URL, `retainContextWhenHidden`; navigation is a
  cache-busting reload, since a src set to the URL it already has does
  not reload. A republish refreshes the panel (EX-2): the active
  model editor's page when one resolves, the page the panel shows
  otherwise — a republish is never left on display stale, whatever has
  the focus.
- **The diagnostics** (`src/diagnostics.ts`): the EX-3 rule — attempt
  buffers per publish, applied on the success records or on the
  failure ones; a location-less macro warning is left off.
- **Tests**: unit in plain node (`test/unit/`, the vscode imports are
  type-only and elided), integration over the real stack
  (`test/extension.test.js`, the committed `test-workspace`, the
  Servicetest skip rule; the JSON reporter writes `test-results.json`
  because this host swallows the spec output). The suite names the
  binary by `sysmlGrpcPath` — `test/service_binary.rb` via `bundle
  exec ruby -Ilib` prints the repo's own `Service.service_binary`
  (PATH, else the checkout's cached build); no service runs in the
  suite — starting one is the extension's own act (EX-5), and the
  first test counts `sysml-grpc` processes before and after the
  preview's stop to pin it. The tests pin the EX rules: publish and
  serve, stop closes the server and stops the service while the site
  stays; a broken model lands in Problems while the published site
  stays. Two lessons pinned
  there: **a timed-out mocha test's `finally` does not run** — the
  suite clears its own leftovers in the setup/teardown hooks — and the
  test workspace is opened by `launchArgs`, not the `workspace` key.
  `npx vscode-test` needs no other instance of Code running. Probes
  use plain `node:http`, never the host's `fetch` (the crash above).

## 6. Invariants — do not break these

1. **Per-page rendering (MC-3).** A representation is converted separately
   on every page that shows it; never cache converted HTML across pages
   unless the cache key includes the page.
2. **Element context only through attributes (MC-5).** Macros must not
   hold "current page" state; read `sysml-element` via `page_element`,
   which takes the nearest attribute up the parent chain (a rep item's or
   a rep/doc body's node) and falls back to the document's. Links (MC-18)
   and warnings (MC-19) read the document's only, via `page_of`, so a
   macro inside model text links and warns on the page it is shown on.
3. **Escape everything that comes from the model.** Inline macros return
   text that Asciidoctor writes verbatim (macros run after the
   special-characters substitution): use `Macros.escape` (which is
   `CGI.escapeHTML`). List/table text is substituted: use
   `passthrough`.
4. **Model text is never read as AsciiDoc markup, except `doc` bodies**,
   which `sysml-doc` deliberately parses (MC-10), the representation
   bodies `sysml-rep::` deliberately parses (MC-27), and the
   representation bodies `sysml-rep:` deliberately reads as inline
   AsciiDoc (MC-16).
5. **Folders follow element names, titles do not** (PT-1, PG-8). Changing
   a representation's title must never move a page.
6. **Nothing is written on failure**, and only a marked folder is
   replaced.
7. **A failing macro never stops the run** (MC-19): it leaves a
   placeholder and a warning. Only a cancelled conversion re-raises.
8. **Every macro name starts with `sysml-`** (MC-1) and is documented in
   `docs/macros.adoc` (MC-6) and in `requirements.org`.
9. **Custom macros live in groups** (MC-4, the Asciidoctor registry
   reset): a macro registered directly on the Asciidoctor registry —
   built-in or the host's — vanishes from the second document on. Every
   registration goes through a group (`:sysml` for the built-ins, one
   named after the macro for the host's).

## 7. Adding a macro

1. Add a requirement (`MC-n`) to `requirements.org`.
2. Add a fixture model in `testdata/<case>/` whose `//` notes state the
   expected output (see `testdata/metadata/` and `testdata/values/`).
   Check it parses: `bin/sysml-publish -model testdata/<case> -out /tmp/x`.
3. Create `macros/<name>.rb` with a constant for the name (e.g.
   `Value = "sysml-value"`) and `Macros.register_<name>(reg)` taking the
   shared `Registry`; call it from `Registry#register`'s group activate.
   - Register through `Registry.register_inline`/`register_block` (the
     class methods, with `reg.ad_registry` and `reg.env`), never
     `reg.inline_macro` directly: the class methods give the context
     element, the unescaped target and the macro as written, and turn the
     body's errors into a placeholder and a warning (MC-19). Raise
     errors that say only what is wrong; never add the macro or the page
     to the message.
   - Warn without failing with `call.warn("message")`; the message must
     not repeat the page or the macro.
   - Inline text: return an escaped String (or a node).
   - Block content: return a block (`Asciidoctor::Block.new` with
     `:pass`/`content_model: :raw`, a list, a table), or `nil` to drop
     the macro line.
   - Needs elements without pages: use the element facts or `model.props`
     with the properties you need (cached); a whole-model `model.query`
     only when nothing else answers (DS-4). Needs evaluation: use
     `model.evaluate(qualified_name, ...)`.
   - Never read a standard-library element you only need the name of: its
     `Ref` carries the qualified name, and a read is slow (§13, 13).
4. Test in `test/<name>_test.rb`: convert a snippet with
   `Asciidoctor.convert(src, attributes: { Macros::AttrElement => node_id },
   extension_registry: registry)`. Cover: the page's own element, an
   inherited representation (the usage's page, not the owner's), an
   unnamed element, the "nothing to show" case, escaping, and failures:
   the exact warning and the placeholder (the test helpers record
   warnings). Name the requirement the test pins in a comment.
5. Document it in `docs/macros.adoc` with an example, and verify the
   example end to end with the CLI.

## 8. Testing conventions

What the suite is:

- Minitest, one file per module under `test/`, sharing the fixture models
  in `testdata/` with the old Go suite. Tests go through the real stack:
  fixtures are parsed by a real sysml-grpc, rendered by the Ruby
  Asciidoctor. No mocks, no build tags.
- **`Servicetest.api` gives a test the address of a SysML service**:
  `$SYSML_PUBLISH_TEST_API` when set (a service someone else started),
  else `Service.start` — a `sysml-grpc` found on `PATH`, or one built
  from the OpenSysML checkout (`$OPENSYSML_DIR`, default
  `../sysmlv2/OpenSysML` beside this repo) and run with
  `-port 0 -report-address -health-port 0` — the logic the CLI's
  `-api local` runs. One service per test process, shared by its tests;
  every load and every run takes its `-api` from it. Nothing to obtain →
  the test **skips**, and the skip names the reason, so a CI run without
  a service is visible, not silent.
- The suite is slower over the wire: each test process builds the service
  once, every model read is a round trip. `bundle exec rake test` is on
  the order of a minute; keep an eye on it rather than assuming old
  seconds.
- One folder per fixture under `testdata/`; expected results live as
  `//` notes in the fixture or as tables in the test. Fixtures must be
  committed with the tests that use them.
- `tree` tests assert page paths and representation lists; `site` tests
  assert HTML fragments or exact `warnings`; `macros` tests parse
  rendered HTML; `cli_test` runs `CLI.run` and asserts exit codes, log
  records and files written.
- `docs/example/` is generated output, committed for the README. After a
  change that alters rendered pages (templates, CSS, macros, the model),
  regenerate it: `bin/sysml-publish -api local -model model -out docs/example`.
- The user's `model/` is not a test input by itself, but `tree_test`'s
  `load_uav` loads it (the fixture it replaced, `testdata/uav`, never
  existed) — so a broken `model/` shows up in the tree tests.

Rules for new tests:

- Use the real service (`Servicetest.api`); never hard-code an address.
- **Every test carries a comment naming the requirement it pins** (the
  December 2026 coverage audit's convention).
- Close what you open: `t.cleanup { model.close }` for a loaded model.
- Table-driven tests use a slice of named cases and `assert_<x>` per
  case, not a hash (random order).
- Assert exact values where they are known (whole lists, full warning
  lines), not counts or substrings that also match something else.
  Negative checks must be able to fail: never depend on Asciidoctor's
  whitespace.
- Do not pin the wording of OpenSysML's messages; pin ours and check
  theirs by class (`DiagnosticsError`).
- The suite's own richer wording for a warning (a filter's reason, a kind
  hint, "did you mean …?") is pinned as Ruby's, not as OpenSysML's.
- After writing a test for a rule, break the rule once in the code (drop
  the dedup, change the message) and see the test fail.

Known gaps (carried from the Go suite's review, November 2026, unless
since closed):

1. **Untested behaviour**: the between-pages cancellation check in
   `Render.tree`; `S#write` into an existing empty folder or onto a file;
   the refused replacement at CLI level; cycle safety of inheritance;
   `-h` and the usage-error text; the examples in `docs/macros.adoc`.
2. **`tree` is pure but tested mostly through the service.** Hand-built
   models (a fake behind `props`/`query`) would cover missing owners and
   single- vs multi-valued refs in microseconds.
3. **Duplicated setup** is smaller than the Go suite's but present:
   fixture loading is written in several test files.
4. **Not yet written**: a golden-file test of the rendered smoke site,
   fuzzing of `escape_segment`/`href`/`format_value`.

## 9. Dependencies and their quirks

**OpenSysML** (`client.rb` over the generated `grpc/` stubs, dialing
sysml-grpc):

- The tool pins OpenSysML behaviour to a verified build — the nightly of
  2026-12-15 (`d46482e3e4`) since then; earlier, `v0.13.0` — but has no
  library dependency on
  it: the *service* is OpenSysML, and a user may run one built from any
  tree. The capability preflight (`model_folder`) catches a service
  missing what the client assumes; wire semantics beyond that
  (diagnostic naming, positional names, implicit members) are observed,
  not specified — §13 lists them one by one.
- **`Client#dial` connects lazily.** An unreachable service shows on the
  first call; the capability preflight makes that first call, so a dead
  service fails the run before any model is sent (ER-1's message names
  the address).
- **`ParseSources` carries every document inline**, named by its path,
  `.kerml` with `LanguageKerML`. Diagnostics then name documents by those
  paths, which keeps `file:line:col` diagnostics and the macro-warning
  locations working unchanged.
- **A service that lacks `evaluate_subject` drops `WithSubject` silently**
  (the client does not gate it), and one without `render_view_form`
  refuses the `WithForm` call — either quietly changes what `sysml-value`
  or `sysml-view` show. The preflight requires both.
- **The gRPC deadline**: the gem's `deadline:` takes an absolute epoch
  time; `Client` converts a seconds value.
- **Cancellation**: OpenSysML's cancellation error does not wrap
  `Interrupt`/`StandardError` cleanly (§13, 7); detect cancellation with
  the trap-raised state, not by matching a message.
- **Evaluate** returns typed values; derived units come back qualified
  and quoted (`SI::'m³⋅s⁻¹'`), arithmetic is done in SI base units
  (`10 [km/h] * 2` → `50/9 m/s`), composite attribute values come back
  as `InstanceID`.
- **RenderView** writes a view on the service with `WithForm` (TBD-9):
  `dot` for a diagram, `csv`/`text` for a table. `Views::InProcess` asks
  for DOT, lays it out with `dot -Tsvg`, and asks for the data when the
  view has no diagram form — a table's columns and rows. There is no SVG
  form, so Graphviz stays. A view needs `private import Views::*` and
  `StandardViewDefinitions::*` in the model for `render as…`.
- **Query** returns only the model's own elements, not relationships or
  implicit multiplicities, in declaration order, with one value per
  property (§13, 1); the query properties `body`, `language`,
  `textualRepresentation` exist since v0.13.0 (§13, 3).

**Ruby Asciidoctor** (the gem; replaces the Go's asciidoctorg):

- **The registry is reset per document**: Asciidoctor re-activates only
  the groups of an extension registry when a second document converts.
  A macro registered directly on the registry — including one of the
  host's own — vanishes from the second document on. The built-ins live
  in the `:sysml` group (`reg.groups[:sysml] = grp`), the host's own in
  one named after the macro (`Registry#inline`/`block`); never
  `reg.inline_macro` outside a group's activate.
- **A `Regexp` has no `#scan`**; use `string.scan(RX)`.
- **Verbatim output**: `Asciidoctor::Block.new(parent, :pass,
  content_model: :raw, source: html)`; table construction is manual
  (`Asciidoctor::Table::Column.new(tbl, i, {})`, `tbl.rows.body << cells`,
  `has_header_option = true`, `partition_header_footer`).
- **Escaping differs from the Go's asciidoctorg**: placeholders and
  model text render `&quot;`, not `&#34;` (`CGI.escapeHTML`). Tests
  pin Ruby's form.
- **Inline macros run after the special-characters substitution**, so
  their target arrives HTML-escaped: `'a<b'` as `'a&lt;b'`. Unescape it.
- **A line of the form `[...]` on its own is a block attribute line**,
  not text (easy to trip over in tests).
- **An inline macro in long form needs a target**: `sysml-value:[]` is
  left as plain text, not an error. The macros set `MacroOptions.regexp`
  (`optional_target_rx`, `value_macro_rx`) where the target is optional
  or may hold quoted spaces.
- **The header parse reads the line after a doctitle as the header's
  author metadata** (the `parse_header_metadata` heuristic; its own
  revision check matches nearly every line, so sparing revision lines
  would spare nothing): a macro or a paragraph written directly under a
  rep body's `= Title` line is swallowed and never rendered, without a
  warning (PG-11). `Renderer#body_of` inserts the blank line the header
  needs before the content and `Sources#inserted` moves the warning
  lines back (MC-19); an attribute entry after the title stays header
  metadata, as Asciidoctor reads one.
- **`Asciidoctor::LoggerManager.logger = ...`** replaces Asciidoctor's
  logger per conversion; `AsciidocLog` is that handler, routing in `#add`
  because Ruby 3.4's `Logger.new(IO::NULL)` leaves `@logdev` nil — a
  device-level formatter trick drops every record.
- An error raised by an extension propagates out of `Asciidoctor.convert`
  with its message; identify ours by class (`Macros::Error`,
  `Names::UnknownNameError`), not by text.
- **The converter for another backend** resolves through
  `Asciidoctor::Converter.for("html5")` (the constant is not autoloaded);
  a delegating converter must pass `transform || node.node_name` — the
  default `transform` is nil and `Base#convert` dispatches on it.

**Ruby quirks met in this code**:

- **`Logger.new(IO::NULL)` leaves `@logdev` nil on Ruby 3.4** (initialize
  skips the LogDevice when the device is `File::NULL`): any Logger
  subclass that relies on the device silently drops records. Route in
  `#add` (that is `AsciidocLog`).
- **A `Data.define` constant and a module of the same name clash**
  (`TypeError`): the macro-name constants (`Rep`, `Fig`, `View`, ...) and
  the helper modules cannot share a name — the helpers are named
  distinctly (`Members`, `Ends`, `Ports`, `Figures`, `Mermaid`,
  `ViewNode`, `Values`).
- **Rescuing a constant that is not loaded yet** resolves the wrong thing
  (the `NameError` was ours three times); the macro error classes are
  all required by `macros.rb` up front.

**SysML gotchas met so far**: `derived`, `standard`, `flow` are keywords
(quote them as names); `import` needs `public`/`private`; a `=` value is
fixed and cannot be redefined (use `default`); degrees Celsius is a scale,
not a unit.

## 10. Architecture review

### Strengths

- **Clear, one-directional pipeline** with pure core logic: `tree` does no
  I/O beyond the model reads and decides every page, path and inheritance
  question, which made the requirements testable one by one.
- **One way to read the model** (DS-4): tree and macros read it through
  SysML v2 API operations — Query, element reads, evaluation — and the
  tool delegates those operations to the Service (DS-1): the model is
  parsed and held there, and these reads are its API. Nothing above the
  read layer changed when the transport was moved to gRPC.
- **The macro mechanism is small and uniform**: page context via a
  document attribute, one group, shared helpers for text, links and
  passthrough. Adding a macro changes nothing above the macros module.
- **Safety by default**: nothing written on failure, marked-folder rule,
  HTML escaping at every model→HTML boundary, Asciidoctor in secure
  safe mode.
- **Tests run the real stack** on small fixture models that document
  their own expected output, and every requirement has a test (December
  2026 audit).
- **Requirements traceability**: code comments cite requirement IDs; the
  requirements file records decisions and open questions.

### Weaknesses and risks

1. **Reliance on an only-recently-tagged OpenSysML API on both ends.**
   Element ids are OpenSysML's element-form ids, and several behaviours
   (trailing spaces, unit spellings, derived `type`, implicit
   multiplicities) are observed, not specified. The client and the
   service it dials must agree on wire semantics the preflight cannot
   check; an OpenSysML upgrade can change pages silently (§13 lists what
   has already).
2. **Rendering cost scales with pages × inherited representations ×
   macros.** Every page re-converts every representation it shows (MC-3),
   and `sysml-value` calls the evaluator per macro per page. Model reads
   are cached, so repeated lookups are cheap; the inheritance walk reads
   every usage's and definition's specializations once (`-v` logs the
   counts). Fine for small models; a definition shared by hundreds of
   usages multiplies the conversions.
3. **Rendering needs the live service.** Macros read the model through
   `Model`; reads, evaluation and view rendering are RPCs to sysml-grpc,
   and every uncached read is a round trip. The caches (the per-element
   property cache, the name, metadata, kind and connection indexes) carry
   the repeats, and a slow service slows rendering proportionally.
   Rendering stays tied to the model's lifetime, for this tool and for
   any program using the macros.
4. **Source locations are found by text.** The model gives no source
   positions (§13, 15), so a failing macro's file and line come from
   matching the representation's body against the model files: two
   identical bodies are both located at the first, and a body OpenSysML
   changes beyond its indentation is not found (the warning then has no
   location). Failures pass silently in CI: the run succeeds, by decision
   (MC-19).
5. **Test gaps** (§8): the main paths are covered, but several stated
   rules are not (cancellation during rendering, `write` edge cases,
   inheritance cycles), and the docs' macro examples are checked by
   hand.
6. **Value formatting heuristics** (`format_unit` strips package prefixes
   and quotes; rationals become floats) are reasonable but unspecified
   for units with spaces or for values beyond float precision.
7. **`S#write` is not atomic** (clear, then write).
8. **The gems are pinned to a Ruby 3.4 world**; a Ruby upgrade or a new
   Asciidoctor can change escaping or extension behaviour the tests pin
   (the `&quot;` form, the registry reset, the Logger quirk). Keep the
   pins in `Gemfile.lock` honest: bump deliberately, run the suite.

### Observability review (December 2026)

**What a run emits.** One channel, stderr: every message is one
structured record — `level`, `msg`, keyword pairs (slog's record shape,
`log.rb`). The CLI writes text by default (no timestamps: a person
watching the run does not need them) or JSON with a UTC `time`
(`-log-format json`; `-v` adds the DEBUG records, each stage and page
with its `duration`). A package never logs an error — it raises, and
`run` logs it exactly once: a model error is one `model error` record
per diagnostic (ER-2), a failing macro is a `MacroWarning` line in the
site's warnings, a usage error is one raw line (it goes out before the
logger exists, and it is for the person, not for tooling). Asciidoctor's
own messages arrive as records at their severity (`CLI-6`),
`msg="asciidoc: …"`, with `element` and, when the message carries a
line, `location`. The run's outcome itself is the exit code (0/1/2/130)
and what was or was not written.

**Field vocabulary.** The keywords a record may carry are a small, flat
set; new records join it, never fork it:

| field | meaning |
|---|---|
| `element` | a page's or element's qualified (or positional) name |
| `address` | the SysML service's address |
| `duration` | a stage's, page's or call's wall time, as `"123.45ms"` |
| `files`, `pages`, `elements`, `queries`, `element_reads`, `cache_hits`, `warnings` | counts |
| `diagnostic` | the service's diagnostic text |
| `path`, `landing` | a written file |
| `location` | `file:line` a message is about |
| `page`, `macro` | a warning's page element and macro as written |
| `properties`, `expression` | what a read asked for, what an evaluate evaluated |
| `version`, `capabilities` | what the SysML service answered about itself |

**Conventions.** Severity: ERROR means the run failed; WARN is data the
user should see (the warnings); INFO is the run's progress (one record
per written page and one for the site); DEBUG is measurement. One record
per error — a package raises, never logs, so an error is logged or
raised, never both. A `duration` is a string, the one form for text and
JSON. A feature is not done until it is observable: a new stage or read
carries its duration and its counters, or says why not.

**The five service signals, translated.** The observability playbook of
a long-running service (metrics, traces, profiles, RUM, alerts)
translates to this one-shot CLI like this: **logs** are the structured
records; **metrics** are the model's `Stats` counters, surfaced at the
end of the run and per stage; **traces** are the stage, page and
slow-call `duration` records — proportionate spans, no OpenTelemetry,
whose setup would outgrow a run that lasts seconds; **profiles** are a
troubleshooting tool (`stackprof`, `rbspy` against a slow render), never
an always-on signal; **RUM, dashboards and alerting are non-goals** —
the site is static output, and a consumer of `-log-format json` builds
whatever alerting it needs on top. The cardinality rule carries over
intact: a record's fields are bounded values, never a per-item
identifier beyond `element` and `location`.

**Gaps.**

1. ~~The read layer is unobserved.~~ **Closed (December 2026):** the
   final `site published` record carries the run's totals — `queries`,
   `element_reads`, `cache_hits` — across the tree stage and the macros'
   reads together.
2. ~~Slow reads have no record.~~ **Closed (December 2026):** the model
   logs a DEBUG `slow read` / `slow evaluate` / `slow query` record for
   any call over 100 ms, with the element (its qualified name), the
   properties or the expression, and the duration.
3. ~~The service is unversioned in the log.~~ **Closed (December 2026):**
   the preflight passing is a DEBUG `service ready` record — `address`,
   the service's `version` and the `capabilities` it answered — so the
   log pins what served the run (ER-1).
4. ~~Warnings are logged as one opaque string.~~ **Closed (December
   2026):** the CLI logs each macro warning as a record with the fields
   apart — `msg` the message, `page`, `macro`, `location` when known —
   and the site keeps the reported lines in `S#warnings` for the
   receivers that want them (MC-7).
5. **JSON durations are strings** (`"123.45ms"`); a consumer that wants
   to aggregate them parses. A numeric `duration_ms` would fork the
   vocabulary — keep the string until a consumer actually needs it.

**Observability recommendations** (cheapest first):

1. ~~End-of-run read totals.~~ Done.
2. ~~A service record.~~ Done — the preflight's DEBUG `service ready`
   record.
3. ~~Warnings as structured records.~~ Done.
4. ~~Slow-read records.~~ Done — in `Model`, not `Client`: the element
   and the property names are the model's to know.
5. Leave the rest as it is: usage errors as raw lines, `duration` as a
   string, the flat field vocabulary.

### Recommendations (in priority order)

1. **Close the test gaps of §8**, cheapest first: the cancellation and
   `write` edges, then a shared fixture helper, then the untested rules.
2. **Move model reading behind the tree**: precompute what macros need
   (metadata defs by name, metadata usages per element) in `Tree.build`
   or a small index built once, so macros never scan the model. Over the
   network this matters: a cached read saves a round trip.
3. **Skip per-page conversion for representations that contain no
   `sysml-` macro** (a cheap substring check), which restores sharing for
   the common case.
4. **Make `write` atomic**: render into a sibling temp folder, then swap.
5. **Tag the OpenSysML assumptions**: keep §13 updated; report new
   upstream issues there as they are met.
6. **Close the observability gaps** (the review above), cheapest first:
   the read totals on `site published`, then the service record, then
   warnings as structured records.

## 11. Open decisions

- **AM-2** — `xref:` links between pages (not scheduled).

## 12. Upstream issues (to report or fix in the dependencies)

- **Asciidoctor (gem)**: the per-document registry reset re-activates
  only groups; a directly registered extension is dropped silently.
  Worked around with the group pattern (§9, §6.9); a library shouldn't
  need that knowledge to keep an extension.
- **OpenSysML**: see §13.
## 13. OpenSysML issues

Problems met in OpenSysML while working on this tool: one entry each, with
the version, what was seen, how to reproduce it, and the workaround used
here. Add an entry whenever a new one is found; mark it **fixed in <version>**
rather than deleting it, and drop the workaround once a newer OpenSysML tag
carries the fix and the tool requires it. The tool verified its reads
against `v0.13.0` (2026-12-09) and, since 2026-12-15, against the nightly
of that date (`d46482e3e4`, the nightly of 2026-12-13's tree 626 commits
on) — there is no library dependency on it: the *service*
is OpenSysML, and the tool's reads were verified against a service built
from those builds. Entries marked "develop" were found against the develop tree
the tag grew from. Every entry was re-checked against `v0.13.0` on
2026-12-09; each says what that re-check found, and the workarounds still
pass the tests.

1. **Query keeps one value per property** (v0.12.1, develop; re-checked
   v0.13.0: unchanged). The query
   evaluator stores only `values[0]` of each selected property
   (`internal/semantic/query/query.go`), and `QueryElement.Properties` is a
   `map[string]string`, so a list cannot be returned at all. Seen:
   `documentation` and `textualRepresentation` of an element with two docs or
   two reps give the first one only. Workaround: query the `Documentation` /
   `TextualRepresentation` elements by `owner`, or read the element with
   `ElementProperties`, whose values are lists.
2. **Query `general` is typing and `:>` only** (v0.12.1, develop; re-checked
   v0.13.0: unchanged). For a
   usage it is its typings, for a definition its subclassifications; a
   usage's subsetting and redefinition (`part y :> x`) are absent, so
   "what specializes X" cannot be asked with one query. Workaround: build the
   generals graph from `ElementProperties(id, "ownedSpecialization")` and
   each relationship's `general`.
3. **No representation properties in Query** (v0.12.1; **fixed in
   v0.13.0**, PR #1926). `body`, `language`, `textualRepresentation` and `locale` were
   unknown query properties (`unknown query property "language"`); v0.13.0
   accepts them and answers — one value each (§13, 1):
   `textualRepresentation` gives the first body, `language`/`body` answer
   for the representation's owner only when it owns exactly one. The tool's
   reads are unchanged: `ElementProperties` for the element's own lists,
   the tree's owner query for rep elements.
4. **Query reports no `type` for a `MetadataUsage`** (v0.12.1; **fixed in
   v0.13.0**): Query answers `type: <def>` for a metadata usage now.
   Workaround: `ElementProperties(id, "metadataDefinition")` — still the
   tool's read, cached with every property read.
5. **Reflective reads of unnamed elements fail without a cast** (v0.12.1;
   re-checked v0.13.0: now unreachable through expressions — the
   positional name fails the expression parse (§13, 6) before any
   reflective read happens). `(X meta SysML::Element).textualRepresentation` and `.documentation`
   evaluate to `null: unsupported: metaobject of an element with no
   qualified name`; adding `as SysML::TextualRepresentation` (or
   `SysML::Documentation`) and reading `.body` works. Not used here:
   `ElementProperties` replaces it.
6. **Positional names do not resolve in expressions** (v0.12.1; re-checked
   v0.13.0: unchanged in substance). `Evaluate` of `(M::D::'@0' meta SysML::TextualRepresentation).body` fails
   with `unresolved reference: M::D::@0`, although Query and
   `ElementProperties` accept and return positional ids; the unquoted form
   (`M::D::@0`) now fails earlier, at the expression parse. The *subject*
   of `Evaluate` is different: it is read as a qualified name first and,
   failing that, as the element form's id or a positional name
   (`SymbolContext.Lookup` in the service), so an element id
   (`Values__custom__mass`, as `ElementProperties` reports one) or even
   `Values::Pump::@0` works as the subject; it is references *inside* the
   expression text that fail.
7. **The cancellation error does not wrap `context.Canceled`** (v0.12.1;
   re-checked v0.13.0: unchanged — a CANCELLED `StatusError` whose message
   is "context canceled", `errors.Is(err, context.Canceled)` false):
   detect cancellation with `ctx.Err()` (§5.5).
8. **The unit `m^3/h` is rejected** (v0.12.1 with "Must be a valid
   feature"; v0.13.0 with "a multiplicity bound must be a literal or a
   feature name (KerML.xtext MultiplicityExpressionMember)"; cause not
   investigated).
9. **View rendering is not public API** (v0.12.1; **fixed in v0.13.0**,
   first on develop `56febd38bcad`, 2026-11-11): the DOT and Mermaid writers are in
   `internal/ir/view`; `RenderView` gave only the view's data, and
   `RenderViewRequest` had no form. `WithForm` now writes the view (DOT,
   CSV, Mermaid, …), and `views.InProcess` uses it; there is no SVG form,
   so Graphviz still lays a diagram out (TBD-9, MC-21). Also on v0.13.0: a
   table view refuses the diagram form (INVALID_ARGUMENT, "a table
   rendering is not written as dot; ask for text, markdown, csv or tsv");
   `views.InProcess` already answers that by asking the data form and
   showing the table.
10. **Export changes between v0.12.1 and develop** (not bugs, but they
    changed this tool's output; both hold on v0.13.0, pinned by the
    member-list fixture): every usage owns an unnamed `Multiplicity`
    member, its implicit `[1..1]` included (left out of the members `sysml-member-list` lists); a
    usage's `type` includes the types it gets through subsetting or
    redefinition.
11. **v0.13.0 needs goldmark v1.8.7** while v0.12.1 used v1.8.6; a module
    cache filled for v0.12.1 cannot build v0.13.0 with `GOPROXY=off`.
12. **`ElementProperties` lists library relationships it cannot read**
    (develop; re-checked v0.13.0: unchanged). `ScalarValues::Real`'s `ownedSpecialization` holds a
    `Subclassification` whose id (`bead6e69-9665-…`) `ElementProperties` answers
    with "no such element". Reproduce: a model with `attribute mass :
    Real;`, read `ownedSpecialization` of the type of `mass`, then `general`
    of the relationship. Workaround: `model.Generals` skips relationships it
    cannot read, so specialization chains stop at such library elements.
13. **Reading a library element is slow** (develop; re-checked v0.13.0:
    unchanged — the first `ElementProperties` of `ScalarValues::Real` took
    ~0.9 s). The first
    `ElementProperties` of any standard-library element builds the element
    form of its whole library document (`LibraryElementForm` →
    `modelToRDF`): about 3 s to build the tree of `model/` when the
    inheritance walk followed generals into `ScalarValues` and the base
    part definitions. Workaround: `model.Contains` (the model's own ids,
    from the all-elements query in `Load`) stops `Generals` at library
    elements without reading them; type names come from the reference's
    qualified name, also without a read.
14. **No source text for expressions** (develop; re-checked v0.13.0:
    unchanged). `ElementProperties` of an
    expression gives its parts (`operator`, `argument`, `referent`, a
    literal's `value`) but not the text as written, which the API JSON
    export carried as `sysx:sourceText`. Seen: the metadata default
    `1 + 2` is an `OperatorExpression` with two `LiteralInteger`
    arguments. Workaround: `metadataIndex.valueText` writes literals,
    references and operators back; any other expression shows as its
    metaclass name.
15. **No source positions for elements** (develop; re-checked v0.13.0:
    unchanged). Neither `Query` nor
    `ElementProperties` gives the file and line an element is declared at;
    only diagnostics carry a `Span`. A comment body is also not its text as
    written: OpenSysML strips the common indentation and the line break
    after `/*`. Seen: the representation
    `/*⏎    At sysml-value:position[], …⏎    */` reads back as
    `"At sysml-value:position[], …\n"`. Workaround: `render.sources` matches
    the body's lines, whitespace aside, between `/*` and `*/` in the model
    files to place macro warnings (MC-19, §5.3).
16. **`Feature::type` is the derived feature type** (seen on the service at
    `34f6f6ce49`, 2026-11-15; OpenSysML #2198, between the pinned develop
    and that build; re-checked v0.13.0: unchanged, the member-list fixture
    passes). `type` now answers a feature's written typings and the
    types it inherits through subsetting and redefinition, with a written
    type another written one specializes folded away — KerML 1.1
    §8.3.3.3.4 `deriveFeatureType`: `Sport :> Wheel` with
    `part both : Wheel, Sport` answers `[Sport]`, where the pinned develop
    answered `[Wheel, Sport]`. `sysml-member-list` follows the API's
    answer (DS-4); the written typings are in api-json's
    `sysx:mappingValues` only, which `GetElementProperties` does not
    expose. Updated the fixture notes, the test and MC-12's example.
17. **Docs of `assume`/`require` constraint members are not exported**
    (seen on the current checkout, 2026-12-03; re-checked against
    `533687675d` the same day and against v0.13.0 on 2026-12-09: unchanged
    — `documentation`, `ownedComment` and `ownedMember` still all empty. **Fixed in the nightly of
    2026-12-15** (`d46482e3e4`, 626 commits past `nightly-20261213`): a `doc` written in the body of
    `assume constraint … { doc /* … */ }` or `require constraint …` is
    nowhere readable: the all-elements `Query` lists no `Documentation`
    element owned by the constraint, `ElementProperties` answers
    `documentation`, `ownedComment` and `ownedMember` empty, and the query
    `documentation` property is `""`. A plain `constraint` in the same
    requirement, an `attribute`, a constraint owned by a part and the
    requirement's own `doc` all export theirs. The reflective layer supports
    the read (`deriveElementDocumentation`); the element form does not
    synthesize the `Documentation` elements. Workaround: none —
    `sysml-assumptions` (MC-31) reads `Model.Docs` per assumption and
    shows `name: doc`, which now answers with the docs carried: the
    fixture and test were updated to the new answers, the code is
    unchanged.
18. **Value expressions are owned members; untyped usages get their base
    type** (seen on the current checkout, 2026-12-03, ~500 commits past the
    pinned develop; re-checked v0.13.0: unchanged, both shapes as here).
    Two export shape changes, both visible through
    `ElementProperties`:
    - A feature's `value` property answers nothing; its value expression is
      now the feature's owned member (id suffix `_pvalue`, an element of an
      expression metaclass such as `LiteralString` or
      `OperatorExpression`), beside the multiplicity member (§13, 10) and any
      nested feature (a def attribute's `attribute order` child is an
      owned member too, metaclass `AttributeUsage`). Workaround:
      `metadataIndex.valueOf` reads `ownedMember` and takes the first
      member whose metaclass is a value expression (`Literal*` or
      `*Expression`; no `*Usage` is either).
    - A usage with no written type answers its implicit base type in
      `type`: an untyped `port` gives `[Port]`, an untyped `part` `[Part]`,
      an untyped `interface` `[BinaryInterface]` — as §13, 16 gives written
      typings and inherited ones. `sysml-member-list` follows the API's
      answer (DS-4); the member-list fixture notes and tests were
      updated.
19. **RenderView honors a view's `depth`** (seen on the current checkout,
    2026-12-03; re-checked v0.13.0: unchanged — the example model's
    `avionicsInterfaces`, depth=1, still folds the deeper parts under a
    stub). A view's diagram folds the parts deeper than `depth` under
    a stub ("nested deeper than 1 level; not shown") where the pinned
    develop ignored the attribute and drew the whole exposed tree; its data
    form lists the view's own attributes (an `attribute depth = 1;` in the
    view) among the rows too. The tool renders what the service gives
    (DS-4); no workaround, and `docs/example` shows the folded diagram.
20. **Implied specializations of semantic metadata export for usages
    only** (seen on the current checkout, 2026-12-03; re-checked v0.13.0:
    unchanged, `TestSemanticMetadataInheritance` passes). The base type of a
    `SemanticMetadata` annotation (`#adoc part p;`, SysML v2 §7.27) makes
    the annotated element specialize it: a usage subsets the plural feature
    the definition binds, a definition subclassifies its type
    (`internal/semantic/semantics/metadata.go`). `ElementProperties` of an
    annotated **usage** shows nothing new (`ownedSpecialization` stays
    empty), but the derived `type` carries the base (`Adoc::AdocPart`) when
    the usage has **no written type**, so `Model.Generals` reads it there. A
    usage with a written type or a subsetting (`#adoc part wing :> UavPart`)
    answers only that type, so the base is lost; the example model types its
    template `UavPart : Adoc::AdocPart` explicitly to carry the skeleton to
    the parts that subset it. An annotated **definition**'s implied
    subclassification is visible in no read: `type`, `ownedSpecialization`
    and `general` are all empty, so `#adoc part def PD;` keeps no
    representation and gets no page until the export answers it.
    Reproduce: `testdata/adoc/`, `TestSemanticMetadataInheritance`.
21. **Evaluate cannot judge an annotation-feature comparison the way a
    filter condition does** (seen on the current checkout, 2026-12-04;
    re-checked v0.13.0: unchanged, the member-list fixture pins the
    divergence). A
    filter condition's feature read (`FilterFeature`,
    `internal/semantic/semantics/filter.go`) answers the value the
    candidate's annotation of the metadata type binds the feature to, but
    the runtime value evaluator `Evaluate` serves has no candidate context:
    `(as T).f` is an unsupported node (`*ast.CastExpr`, eval.go), and the
    bare reference `T::f` resolves statically, answering the metadata
    def's `default` (2) for every subject, whatever its annotation binds
    (3, 1, nothing). A classification (`@T`, `@@T`) is exact: the runtime's
    `@` operator calls `semantics.EvalClassification`, the same code the
    filter runs. So `sysml-member-list`'s filter (MC-12) delivers
    classifications and boolean combinations of them exactly, while a
    feature comparison in a filter judges every member by the def's
    default; `testdata/member-list/` pins the divergence. Workaround:
    none — an upstream ask is to let `Evaluate` evaluate a cast (or serve
    the filter evaluator's verdicts over the API).
22. **A satisfy without a `by` answers the Base library's `that` feature as
    its `satisfyingFeature`** (seen on the nightly of 2026-12-15,
    `d46482e3e4`, 626 commits past `nightly-20261213`; v0.13.0 answered it
    empty). `Query` of a `SatisfyRequirementUsage` written `satisfy req;`
    — no `by`, asserting its subject — now answers
    `satisfyingFeature = Base::things::that`, a standard-library feature
    outside the model, where v0.13.0 answered it empty and the tool took
    the satisfy's owner (MC-30: "the feature written in its by, else the
    element that owns the satisfy"). Reproduce: `testdata/requirements/`,
    `satisfy req;` in `part probe`. Workaround: the req index takes a
    satisfying feature the model does not contain as unwritten and falls
    back to the owner, the reading the semantics intend; the fixture and
    tests pin it. An upstream ask: a synthesized satisfier should either
    stay empty or name an element of the model.
