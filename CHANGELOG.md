# Changelog

## Unreleased

### Changed
- PG-11 is dropped: a line written directly under a representation's
  document title is Asciidoctor's document-header metadata again, and
  is swallowed silently — the renderer no longer separates the title
  from what follows with the blank line the header parse wants. Write
  a blank line after the title (the README's limitations name it). No
  fixture or example model carries the pattern, so no rendered output
  changes.

### Fixed
- The preview pane follows a republish now (EX-2): after every `site
  published` or `site republished` record the panel shows the site as
  it now is — the active model editor's page when one resolves, the
  page the panel shows otherwise. The refresh used to ride the editor
  sync, so with the preview itself in focus, or a caret over a
  document no page shows, a regenerated site kept the pane stale.
- A layout engine's failure names its whole reason now (MC-21, EX-10):
  a failing program's stderr is kept line by line, joined with `; ` —
  Graphviz writes `Error: Layout type: … not recognized` and only then
  the generic `Layout was not done.  Missing layout plugins?`, and the
  warning named only the misleading last line. The extension's
  renderer bridge answers the command line's messages, the same words
  on both tools.
- The extension's bridge client no longer names `SocketError` in its
  rescue list — the WASM engine loads no socket, the constant does not
  exist in its VM, and Ruby resolves a rescue list's constants at
  match time, so a non-200 bridge answer raised `uninitialized
  constant ... SocketError` instead of the bridge's message. The
  message passes through now.

## 0.8.0 — 2026-12-15

### Added
- The preview renders the model's views (EX-9, EX-10): the
  service-written renderers (mermaid, plantuml, d2) render in the
  engine, the page's mermaid.js drawing the mermaid rendering; dot and
  drawio render through a renderer bridge the extension host runs —
  its `dot -Tsvg` and draw.io's export, named by the `dotPath` and
  `drawioPath` settings, the command line's `-dot` and `-drawio`. A
  dot that cannot run or fails fails its macro with the reason; a
  drawio that cannot run or fails is the source it is (MC-21).
- A `Makefile` at the repository root: `vscode-build` bundles the
  extension, `vscode-package` builds, assembles the Ruby side and
  writes the `.vsix`; `test` runs the Ruby suite, `vscode-test` the
  extension's (unit and integration), `vscode-test-unit` and
  `vscode-test-integration` its halves — the everyday entries, one
  `make` away.

## 0.7.0 — 2026-12-15

### Changed
- The implementation is Ruby, at the repository root (was Go, in `cmd/`,
  `internal/`, `sysml/`, `macros/` and `views/`, with the rendering in
  asciidoctorg). The behaviour and the CLI are unchanged; the AsciiDoc is
  now rendered by the Ruby Asciidoctor gem, so running the tool needs a
  Ruby 3.4 installation and `bundle install` (`bin/sysml-publish`, no
  build step). A host program uses the macros by requiring
  `sysml_publisher` and registering them on an Asciidoctor extension
  registry (`Macros.register`), adding macros of its own with
  `Registry#inline`/`Registry#block`. The tests are Minitest
  (`bundle exec rake test`), over the same fixtures, the real service and
  the real Asciidoctor.
- OpenSysML is verified against the nightly of 2026-12-15 (`d46482e3e4`;
  was `v0.13.0`). Two export changes came with it (AGENTS §13, 17 and
  22): a `doc` in an `assume`/`require` constraint exports now, so
  `sysml-assumptions` shows an unnamed assumption's docs alone and a
  named one as `name: doc`; and a satisfy without a `by` answers the
  Base library's `that` feature as its `satisfyingFeature`, which the
  requirement macros treat as unwritten — the satisfy's owner stands
  in, the reading the semantics intend.

### Added
- A `renderer` attribute on `sysml-view` (MC-21) selects how a view is
  written: `dot` (the default) as an SVG picture laid out by Graphviz,
  `mermaid` as a `pre` the site's mermaid.js draws in the browser, and
  `plantuml`, `d2` or `drawio` as their source in a listing. Table and
  matrix views are shown by `dot` only. A host renders a named renderer by
  implementing `macros.RendererViews`; one that does not fails the macro
  rather than quietly writing `dot`.
- A block macro `sysml-value-table::[<element>][filter=<expression>]`
  (MC-34) shows an element's attributes and their values as a table: its
  own attributes first, then those it inherits through its general types,
  nearest first, a redefinition replacing the attribute it redefines
  (transitively, so a `:>>` chain leaves one row). Values are read with
  the element as the subject and shown as `sysml-value` shows them; an
  absent value shows `(no value)`, a composite one `[composite]`, one
  that cannot be evaluated `(no value)` — the last two with one warning
  naming the attributes concerned. Attribute names link to their pages
  (MC-18); a standard-library type contributes no rows. `filter` is the
  element-filter expression of `sysml-member-list`, judged per row; no
  rows drops the macro line.
- A representation body shown by a list macro's `rep` attribute can be a
  line plus an attached block. A body whose first non-blank line is an
  AsciiDoc header (`= Round wheel`) gives the item the header's title as
  its text and the content after it as blocks attached under it — a
  nested list, a table, `sysml-doc`, another list macro, any block
  content. A body without a header gives the item the empty `{empty}`
  line and attaches the whole body as its blocks. The same header is the
  element's page title (PG-10), so one body titles the element's page
  and, in a list, the item. All eight list macros take the split; the
  macros in the title and the attached blocks describe the item's
  element, and links lead from the page the list is on.
- `sysml-catalog` takes a target naming the view whose exposed elements the
  table shows (`sysml-catalog::protocolCatalog[]`), read as `sysml-name`
  reads an element (MC-15); without one the context element is the view, as
  before. The target must be a view typed by the standard library's
  `GridView`, directly or through a view definition specializing it; any
  other element or view fails the macro with a warning, as does the
  context element of a page whose view is not typed by `GridView`.

### Fixed
- A macro or a paragraph written directly under a representation's
  document title renders now (PG-11): Asciidoctor's header parse read
  the line after a doctitle as the header's author metadata and
  swallowed it, silently. The renderer separates the title from what
  follows with the blank line the header needs, and the warnings'
  model locations are kept (MC-19).
- The site folder itself survives a run: `Site.Write` clears the folder's
  contents (stale pages included) but no longer removes the folder, which
  a run into a folder bind-mounted into a container needs — a mount point
  cannot be unlinked. The marker rule is unchanged, and the operator's
  permissions on the folder are kept.
- Every page begins with its doctype (PG-12): the template's leading
  copyright lines were emitted verbatim before `<!DOCTYPE html>`, which
  put browsers in quirks mode. The copyright is a footer now, fixed to
  the viewport's bottom right, semi-transparent.
- `sysml-catalog` uses every `expose` statement of its view: the rows are
  the union of all the exposed trees, in statement order, each element
  once. A view with several exposes previously showed only the last one's
  elements.
- A macro inside model text links from the page it is shown on. The body
  context of the change below made `sysml-name`, `sysml-short-name` and
  `sysml-qualified-name` compute their links from the element the text
  belongs to: `sysml-name:[]` inside a rep item named the item's element
  and was then left unlinked (the link would "lead back to the same
  page"), and a targeted name was linked as if from that element's page,
  a path that does not work on the page the text is shown on. The same
  held for the list macros' own links when they run in model text,
  `sysml-fig`'s figure links, and a custom macro's `Call.Link`. Links
  (MC-18) and warnings (MC-7, MC-19 — a failing macro in a rep item warns
  once per page, naming the page's element) now read the page's element
  from the document attribute only, wherever in model text the macro
  runs; the no-target default and relative names still read the nearest
  `sysml-element` attribute up the parent chain. Custom macros get both:
  `Call.Page` is the page's element again and the new `Call.Scope` is the
  context element (`Call.Element` and `Call.Resolve` read the scope).

### Changed
- `sysml-rep:` and `sysml-rep::` show the element's own representations in
  the language, and, when it owns none in it, the nearest one it inherits
  (MC-16, MC-27): its specializations' representations, breadth first,
  nearest first, the first element with the language giving its bodies —
  the walk pages show inherited representations with (PG-7) and the list
  macros' `rep` attribute reads (MC-33). The `sysml-*` macros in an
  inherited body describe the element the body is shown for (the usage),
  not the element that owns it. Before, inherited representations did not
  count and such a macro failed.
- The block macro `sysml-members-list` is renamed `sysml-member-list`, and
  its list's role with it (`sysml-member-list`, for styling). The old name
  is not aliased: a model that still writes `sysml-members-list::[]` gets
  the macro left as plain text, as Asciidoctor leaves any unknown macro, so
  model text must be updated. The package's exported constants follow:
  `macros.MemberList` and `macros.MemberListRole` replace
  `macros.MembersList` and `macros.MembersListRole`, and the source file is
  `macros/member_list.go`.
- Macros in model text describe the element the text belongs to. The
  `sysml-*` macros inside a representation body shown by the list macros'
  `rep` attribute describe the item's element (the member, the connected
  feature, the connection, the listed requirement, the assumption) — not
  the page's element; a representation inherited from a specialization
  shows with the macros describing the item's element, not the
  representation's owner. The same holds for `sysml-rep:` and
  `sysml-rep::` bodies (they describe the rep's element, the target or the
  page's element without one) and for `sysml-doc` bodies (they describe
  the element the docs belong to). Before, every macro without a target
  in any body named the page's element, and relative targets were read
  from it. The context still flows only through attributes: the item,
  block or phrase node carries the element's id as `sysml-element`, and
  the nearest attribute up the parent chain wins over the document's.
  Macros inside an inline `sysml-rep:<target>[]` need asciidoctorg v0.2.2
  (whose glue applies a returned inline node's `subs` with the node itself
  as the receiver); the block and list-item contexts work on v0.2.1 as
  well.
- `sysml-member-list`'s target names the element whose members are shown
  (the page's element without one), and the new `filter` attribute (also the
  second positional attribute, after `rep`) names a SysML v2 element-filter
  expression, read as `expose` reads the filter of
  `expose X::*[<expression>]`: it is evaluated for each member with the
  member as the classified element, through the same code a filter condition
  runs, and only the members it admits are listed, without their types.
  `@T` is the conformance `@T` states — an annotation of a metadata type
  that conforms to `T`, or the member's own metaclass, which is how a kind
  is selected (`sysml-member-list::[filter="@SysML::PartUsage"]`; an
  interface usage conforms to `PartUsage`). A member the expression cannot
  judge is kept, and the macro warns once — an unevaluable filter never
  silently hides model content. The old element and kind name forms are
  gone: `sysml-member-list::Wheel[]` — which listed the members
  specializing `Wheel` — has no direct successor (write a filter over the
  members' metadata), and `sysml-member-list::partUsage[]` is
  `sysml-member-list::[filter="@SysML::PartUsage"]`; a kind name in the
  target fails, saying to write `filter="@SysML::<kind>"`. Known gap: a
  feature comparison in a filter (`@tag and tag::priority > 2`) is judged
  by the service's expression evaluator, which reads the metadata def's
  default, not the value the member's annotation binds; classifications are
  exact (AGENTS §13, 21).
- The inline macro `sysml-rep:[<element>][<language>]` (MC-16) inserts its
  representation bodies read as inline AsciiDoc instead of escaped plain
  text: the body's markup — bold, monospace, links — is processed, the
  other `sysml-*` inline macros in it run and describe the page's element,
  and the literal text stays escaped. Block markup in the body (a heading,
  a list) is not parsed; the block form `sysml-rep::` (MC-27) reads whole
  blocks.
- `sysml-satisfies`' `doc` attribute is overridden by `rep`: with `rep`
  given, `doc` is ignored — not validated — and a fallback item shows the
  requirement's documentation as without it. Without `rep`, `doc` also
  works as the second positional attribute (`[adoc, false]` names the
  language and leaves `doc` unset); the first positional one is `rep` now,
  so the old positional `doc=false` (`[false]`) names the language
  `false`.
- `sysml-iface-ends`' `depth` attribute is the second positional attribute
  (`[adoc, 2]`) since `rep` took the first; the named `depth=` keeps
  working, and the old positional depth (`[2]`) names the language `2`.
- OpenSysML is pinned to the released `v0.13.0` (was a `develop` commit of
  2026-11-11): the first tag carrying everything the tool reads through —
  inline `ParseSources`, the query's representation properties,
  `ElementProperties`, `RenderView`'s written forms and
  `evaluate_subject`. Its tag archive verifies against the Go checksum
  database, so the Docker build no longer needs a sum-database exception
  for it.

### Added
- A VS Code extension, `editors/vscode/`, previews the site beside the
  editor: the publisher runs in process under WASM Ruby (the package
  carries the engine, the gems and the tool's `lib` — no Ruby, gems or
  launcher installed), the only external piece a sysml-grpc the
  extension starts and stops with the preview (`sysmlGrpcPath`, EX-5).
  The preview serves the site, follows the editor's document and caret
  through the site manifest (EX-2), and reports the model's errors and
  warnings in Problems (EX-3). The workspace's own Ruby macros load
  from the `macrosDir` on every publish, watched like the model (EX-7),
  and the model folder is the workspace itself by default. Settings
  changes are a restart, the way a restarted run re-reads its config.
- The run's records are observability (CLI-6, §10's review): the final
  record carries the read layer's totals, a read, evaluation or query
  over 100 ms is a DEBUG record with its duration, the capability
  preflight reports the service's version and capabilities (`service
  ready`, ER-1), macro warnings are records with their fields apart,
  and Asciidoctor's own messages are records at their severity.
- The `drawio` renderer of `sysml-view` draws its view as an image:
  draw.io's export command (`-drawio CMD`, `drawio` from `PATH` when
  omitted) turns the rendering into SVG, as Graphviz's `dot` does for
  the default renderer. A machine without draw.io shows the rendering's
  source, as it did — the listing is the rendering either way (MC-21,
  CLI-8).
- The sidebar hides and shows itself (SB-9): a button on it hides it, a
  button at the page's left edge shows it again; the choice is
  remembered across the site's pages, the width and the branches are
  (SB-5, SB-6). A page whose script does not run keeps the sidebar.
- The `rep` attribute of the list macros (MC-33): `sysml-member-list`,
  `sysml-iface-ends`, `sysml-ifaces`, `sysml-derived-from`, `sysml-derives`,
  `sysml-satisfied-by`, `sysml-satisfies` and `sysml-assumptions` take
  `rep=<language>` (also the first positional attribute), and each list
  item's text becomes the item element's representation in that language,
  read as inline AsciiDoc like `sysml-rep` inserts a body — the element's
  own representation first, else the nearest inherited one, which is how
  `#adoc` members show their library representation. An element without a
  representation in the language, own or inherited, keeps the default item
  text, and the macro warns once, saying how many items fell back.
- The block macro `sysml-satisfies::[<element>][]` (MC-32), the reverse of
  `sysml-satisfied-by`: the requirements the element satisfies — every
  satisfy assertion whose satisfier (its `by`, else its owner) is the
  element, each linked to its page and followed by the requirement's
  documentation as escaped plain text. The documentation is shown by
  default; `doc=false` (named, or the positional `false`) leaves it off.
  Any element can satisfy, so the target need not be a requirement. The
  requirements come from the same shared requirement index (MC-3), which
  now also maps each element to the requirements it satisfies.

## 0.6.0 — 2026-12-03

### Added
- The `#adoc` documentation library, `model/libraries/Adoc.sysml`: the
  user-defined keyword `#adoc` for parts, actions, requirements and
  interfaces, and the asciidoc page skeletons the keyword brings. Writing
  `#adoc` on an element annotates it with `metadata def <adoc> AdocMetadata
  :> SemanticMetadata` (SysML v2 §7.27), whose base type makes the element
  specialize the matching abstract definition — `AdocPart`, `AdocAction`,
  `AdocRequirement` or `AdocInterface` — and inherit its asciidoc
  representation, so an annotated element's page shows the skeleton without
  the model writing any representation of its own. A definition's implied
  subclassification exports nowhere yet (AGENTS.md §13, 20), so an annotated
  definition gets no skeleton until the export answers it. The example
  model's power and payload interfaces and its three requirements are
  documented with `#adoc` alone.
### Changed
- The inheritance walk follows the API's derived `type` answer in addition
  to the owned specializations (PG-7): a usage's `type` carries the types
  its semantic metadata's base type implies, so `#adoc` reaches the pages
  of the annotated usages.

### Added
- The block macro `sysml-rep::[<element>][<language>]` (MC-27): the
  representation in that language that the element owns, the same read as
  the inline `sysml-rep`, but each body parsed as AsciiDoc into one open
  block, so markup in the representation works and `sysml-` macros in it
  run and describe the page's element. This is the second reading of model
  text as AsciiDoc, with `sysml-doc` (MC-10).
- Four small requirement relationship macros, to compose on a requirement's
  page in its own AsciiDoc representation, one bullet list each, replacing
  the removed `sysml-requirement` (MC-28..MC-31):
  `sysml-derived-from::[<element>][]` — the requirements it derives from;
  `sysml-derives::[<element>][]` — the requirements derived from it;
  `sysml-satisfied-by::[<element>][]` — what satisfies it (each satisfy's
  `by` feature, else the satisfy's owner); `sysml-assumptions::[<element>][]`
  — its `assume constraint` members as `name: doc`. An empty list drops the
  macro line; a target that is not a requirement fails with a warning.
  The satisfies and the derivation connections are found by one reverse
  index over the model, built on first use and shared by every page (MC-3).
  OpenSysML currently exports the docs of `assume`/`require` constraints of
  a requirement to nowhere (AGENTS.md §13, 17), so an assumption shows its
  name alone.
### Removed
- The block macro `sysml-requirement::[<element>][]` (MC-26): its details are
  now composed of the four relationship macros above and `sysml-doc::[]`,
  written in the requirement's own representation (see `docs/macros.adoc`).

## 0.5.0 — 2026-11-22

### Changed
- The example model in `model/` is now a multi-file fixed-wing UAV: the whole
  system (`System::uavSystem`) contains the UAV and its ground remote control,
  the UAV subsets a general UAV (`UavKinds::uav`), and the model demonstrates
  inherited representations, interface figures, views and values across files.
  The UAV is a 50 kg air vehicle with a payload radio, its CAN bus as one
  interface (`canBusLink`) joining the digital systems' CAN ports, and a
  power line with a BEC and a motor controller.
  `docs/example/` is regenerated from it.
- The tool no longer parses the model itself, and holds no model in memory
  (DS-1): it sends the model files' text to a sysml-grpc service (OpenSysML),
  which parses the model, holds it, and answers the tool's reads. Every run
  names the service with `-api ADDR` or `[source] api` in the config file
  (CLI-9, CFG-6); there is no default address, and a service that cannot be
  reached, or lacks a capability the tool needs, fails the run (ER-1) with a
  message naming the address. The tests start their own sysml-grpc
  (`internal/servicetest`) and skip when they cannot get one.
- `sysml-members-list` shows the types the API's `type` answers, which since
  OpenSysML #2198 is the KerML derived feature type: a written type another
  written one specializes is folded away (`Sport :> Wheel` with
  `part both : Wheel, Sport` shows `(Sport)`, not `(Wheel, Sport)`).

### Added
- The block macro `sysml-fig::[<element>][]` (MC-25): a Mermaid figure of an
  interface or of a part, drawn in the browser by the vendored
  `mermaid.min.js` (mermaid 12, ELK layout) in OpenSysML's Mermaid
  interconnection style. An interface's figure: the ends' common ancestor as
  the frame, the parts on its ends and the parts between, each end's
  feature, and the edges — one between the end features for an interface
  with two ends; one with more is drawn as a node of its own where the
  model owns it (inside its nearest drawn box ancestor), the end features
  joining it one edge each. A part's figure: the part's box
  with its owned ports, and, for every connection they are on, the other
  ends' features and their owner parts — beside the part's box, or inside it
  when the model owns them there; a connection with more than two ends is
  drawn as a node of its own where the model owns it, its ends joining it.
  A box's title carries the keyword line above the name, and the box's
  contents are drawn below all the title's
  lines. A drawn element with a page, not the page the figure is on, links
  to it in its label, styled as a link. A resolvable target that is neither
  an interface nor a part is written out as the macro text; a target naming
  no element, or a part without ports, fails the macro with a warning. A
  page loads the asset only when it shows a figure, and a site with no
  figure carries no asset.
- Running without a service of your own: `-api local` (or
  `[source] api = "local"`) starts a sysml-grpc for the run — found on
  `PATH` or built from the OpenSysML checkout — uses it, and stops it
  after. A service that cannot be started fails the run saying why (ER-1).
- A resizable sidebar (SB-5): a strip at the sidebar's right edge widens and
  narrows the page tree by dragging; the chosen width is remembered in the
  browser and applied on every page. Double-click, or the arrow keys with the
  strip focused, restores the default width. A page without JavaScript keeps
  the default width, as before.
- Collapsible sidebar items (SB-6): every item with children folds into a
  `details` whose summary carries its link, with a chevron that turns down
  when it is open. Without JavaScript the branches on the current page's
  path are open and the others closed; a small script remembers the user's
  own choices in the browser, keyed by the item's site path, and applies
  them on every page.

## 0.4.0 — 2026-11-18

### Added
- The config file `sysml-publish.toml` (CFG-1..CFG-5): an optional TOML file
  in the working directory or given with `-config`, naming the model folder
  (`[source] dir`), the site folder (`[site] dir`), the site title and the
  base URL. Keys are strict; a flag the user gave wins over the file. An
  example file is in `docs/sysml-publish.toml`.
- The block macro `sysml-catalog::[]` (MC-24): on a view's page, a table of
  the view's exposed elements that carry the view's filter metadata — one
  row per element, the Name column linked to the element's page, one column
  per attribute of the filter metadata def, labelled by the attribute's
  representation body (else its name) and ordered by its `order` literal.
- Sortable tables (SB-4): every table with a header row is sortable in the
  browser — clicking a header sorts the rows by that column, ascending
  first, descending on the second click, with the column marked
  (`aria-sort`, a triangle). The site ships a small script for it; a page
  without JavaScript renders and reads exactly as before.

### Changed
- The repository carries the MIT license (`LICENSE`) and every source file
  a short copyright header.
