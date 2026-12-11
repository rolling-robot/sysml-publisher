# Plan: Ruby rewrite of sysml-publisher

Status: proposed, December 2026.
Companion to the Go implementation, which stays in place as the reference
until the Ruby port reaches parity (then the Go tree is retired in a
separate change).

## Why

The Go version renders AsciiDoc through **asciidoctorg** — the original
Asciidoctor embedded in a Go-owned Ruby interpreter, with a bridge layer
(extension groups, node constructors, a converter, log handling). All of
that exists to reach the one thing only Asciidoctor has: its extension
API. Moving the tool to Ruby removes the bridge entirely: the `sysml-*`
macros are registered with the original Ruby Asciidoctor's native
`Extensions` API, and the whole asciidoctorg dependency (its tags, its
logger quirk, its subs-receiver semantics, its build constraints) drops
out.

## Decisions (agreed)

- **Location**: `ruby/`, alongside the Go tree. *(Moved to the repository
  root on 2026-12-10, when the Go implementation was removed; paths in
  this plan read `ruby/…` as the tree that is now `lib/`, `test/`, `bin/`
  at the root.)*
  The Go implementation remains the working reference during the port.
- **Tests**: Minitest (stdlib). The fixture models in `../testdata/` are
  shared; the Ruby suite runs the same models through the same real
  sysml-grpc service, no mocks.
- **Scope**: core pipeline first, macros staged. This plan covers
  stages 0–5 as the first pass; stages 6–7 are scheduled but not part
  of the first implementation round.
- **No custom-macros API (was Go MC-20)**: Ruby hosts extend by code —
  an Asciidoctor extension can call `Registry.register_inline` /
  `register_block` with the rendering's env directly, or subclass the
  macro classes — no re-compilation, no wrapper API needed. The Go
  `Registry.Inline`/`Block`/`Call` surface and `FormatValue` are not
  ported.

## Dependencies (Ruby side)

| Gem | Use |
|---|---|
| `asciidoctor` (2.0.26, already installed) | rendering + native extensions |
| `grpc` + `googleapis-common-protos-types` | the sysml-grpc client |
| `grpc-tools` (dev) | generates the Ruby stubs from OpenSysML's `api/proto/sysml.proto`; generated code is committed |
| stdlib only | CLI, TOML subset reader, ERB templates, Minitest |

No TOML gem: the config file is a tiny, strictly-checked schema
(`[source] dir/api`, `[site] dir/title/baseURL` — CFG-1..CFG-6), so a
hand-rolled ~100-line strict parser with exact-key validation replaces
the dependency. `dot` is still shelled out to (Graphviz), as in Go.

## Layout

The Go port keeps a public/private split (`sysml/` + `macros/` public,
`internal/` not); Ruby has no such visibility, and no other module is
expected to use the parts, so the Ruby tree is one flat namespace under
`SysmlPublisher` — the split is dropped.

```
ruby/
  PLAN.md                     this file
  Gemfile, Gemfile.lock
  bin/sysml-publish           CLI entry (same flags and exit codes)
  lib/sysml_publisher.rb
  lib/sysml_publisher/
    cli.rb                    flags, wiring, logging (slog -> Logger), exit codes
    config.rb                 TOML subset reader, strict keys, flag precedence
    toml.rb
    service.rb                -api local: find/spawn sysml-grpc, port discovery, stop
    grpc/                     committed generated stubs (sysml_pb.rb, sysml_services_pb.rb)
    client.rb                 the sysml-grpc calls: ServerInfo, ParseSources,
                              Query, ElementProperties, Evaluate, RenderView
    model_folder.rb           Folder.Load: walk *.sysml/*.kerml sorted, ParseSources inline,
                              capability preflight, diagnostics split, all-elements index
    model.rb                  the read layer: Ref, Props cache, element facts,
                              metadata bindings, Evaluate (the Go sysml package)
    tree.rb                   pages, inheritance walk, names, filesystem-safe paths, icons
    icon.rb
    render.rb                 asciidoctor conversion, title assignment, source locations
    site.rb                   ERB layout, sidebar, assets, marked-folder write
    views.rb                  RenderView -> dot/Graphviz, tables
    macros/                   the sysml-* macros as native Asciidoctor extensions
    templates/page.html.erb
    assets/                   copied from internal/site/assets (CSS/JS/fonts, licences)
  test/                       Minitest suite; fixtures come from ../testdata/
```

## Key translations from the Go design

1. **The service stays.** DS-1 is unchanged: the Ruby tool also sends
   file text to sysml-grpc and reads it back over Query /
   ElementProperties / Evaluate / RenderView. Only the client moves from
   Go's Connect client to the `grpc` gem with generated stubs
   (`-port 0 -report-address -health-port 0` parsing for `-api local`
   is ported from `internal/service`). One gem quirk goes in the client:
   the gem reads a numeric `deadline:` as an absolute epoch time, so
   seconds-from-now are converted to `Time.now + seconds` in one place.
2. **Macros become native extensions.** The Go bridge's `inline`/`block`
   wrappers, `Passthrough`, node construction and placeholder-on-failure
   logic are reimplemented once against `Asciidoctor::Extensions`
   (`InlineMacroProcessor` / `BlockProcessor` / `BlockProcessor` with
   `parse_content`). Failure policy MC-19 is preserved: a macro that
   fails returns a placeholder node and appends a warning; the run
   succeeds. Element context still flows only through the
   `sysml-element` document/parent attribute (MC-5), resolved by walking
   parents as `pageElement` does.
3. **Per-page conversion is kept (MC-3)**, including the caveat: never
   cache converted HTML across pages unless the page is in the key.
4. **Escaping**: template output uses `ERB::Util.html_escape`; anything
   from the model injected into substituted AsciiDoc positions goes
   through `passthrough(escape(html))` as the Go helpers do.
5. **Warnings**: same shape (`page, macro, message, location`), same
   dedup key (page+macro, never text — MC-7), same `file:line` source
   location search (whitespace-insensitive body match between `/*` and
   `*/`, MC-19). Asciidoctor's own log messages are routed to the run
   logger through Asciidoctor's Ruby logger API (no need for the Go
   slog handler bridge).
6. **Templates**: `page.html.tmpl` (html/template) becomes
   `page.html.erb` with the same output; assets are copied verbatim.
7. **Tests**: `servicetest.API(t)` becomes a Ruby helper —
   `ENV['SYSML_PUBLISH_TEST_API']` or spawn/build from
   `../sysmlv2/OpenSysML`, skip when unavailable, one service per test
   process. Fixture notes in `../testdata/*/` document expected output
   for both suites. `go test` parity is the acceptance bar per stage.

## Stages

- **Stage 0 — scaffold**: `ruby/` layout, Gemfile, CLI skeleton with
  flags, TOML config (strict keys, flag precedence), logging, exit codes
  0/1/2/130, usage errors. Test: config/CLI unit tests.
- **Stage 1 — service client**: proto codegen (committed), dial, lazy
  failure on first call, `ParseSources` with inline documents named by
  path (KerML language tag), diagnostics split, capability preflight
  (`parse_sources`, `query`, `element_properties`, `render_view`,
  `render_view_form`, `evaluate_subject`), all-elements query index,
  `-api local` spawn/stop. Test: against a live service, skip logic.
- **Stage 2 — model reads**: `Props` cache, element facts, metadata
  bindings, `Evaluate`. Library-element reads avoided as the Go code
  does (refs carry qualified names). Test: fixture-driven facts tests.
- **Stage 3 — tree**: representations query + adoc/asciidoc filter,
  inheritance BFS over generals (nearest first, cycle-safe, stopping at
  library elements), page selection, owner chains, declaration order,
  filesystem-safe paths with `unnamed-N`/clash suffixes, icons (SB-7/8)
  with grammar-checked `iconColor`/family. Test: page paths and rep
  lists from `testdata/` fixtures.
- **Stage 4 — render + site**: one Asciidoctor run per page (native API,
  per-run extension registry carrying the model/pages env), pass-1
  conversion with `sysml-element` document attribute, pass-2 sibling
  title assignment (document title, `untitled-N`, `-N` dedup), empty
  ancestor pages use the element name; ERB page layout, landing page,
  assets, marker; `Write` refuses to replace an unmarked non-empty
  folder and clears before writing. Test: HTML fragment assertions.
- **Stage 5 — core macros**: `sysml-name`, `sysml-short-name`,
  `sysml-qualified-name`, `sysml-doc`, `sysml-member-list`,
  `sysml-metadata-table`, `sysml-value-table`, `sysml-value` — through
  the native extension API, with `nameIndex` lookup (segment walk +
  library qualified names + unique plain name), metadata index
  (attributes over generals, redefinition folding, value text
  reconstruction), filter judging via `Evaluate`, links only through the
  converter (`link` anchors, never raw `<a href>`). Tests mirror the Go
  macro tests, same fixtures.
- **Stage 6 — remaining macros** (scheduled, second round):
  `sysml-rep`/`sysml-rep::`, `sysml-derived-from`, `sysml-derives`,
  `sysml-satisfied-by`, `sysml-satisfies`, `sysml-assumptions`,
  `sysml-iface-ends`, `sysml-ifaces`, `sysml-fig` (Mermaid),
  `sysml-catalog` (MC-24) — one commit per macro; the custom-macros
  API is dropped (see Decisions).
- **Stage 7 — views + parity closeout** (scheduled, second round):
  `views` (RenderView with forms, dot layout via Graphviz),
  `sysml-view`, regenerated `docs/example` for the Ruby site, full
  fixture-suite parity, README/AGENTS updates.

## Tests

The suite is `ruby/test/`, Minitest, mirroring `lib/`:

```
ruby/test/
  test_helper.rb          loads the lib, the service helper, common setup
  servicetest.rb          the suite's service address (internal/servicetest's analog)
  config_test.rb          stage 0: config file, strict keys, flag precedence
  toml_test.rb
  cli_test.rb             exit codes 0/1/2/130, usage errors, log records
  model_test.rb           stages 1-2: load fixtures, facts, metadata
  tree_test.rb            stage 3: page paths, representation lists from ../testdata/
  icon_test.rb
  render_test.rb          stage 4: title assignment, warning locations
  site_test.rb            HTML fragment assertions, marked-folder write rule
  macros/                 stage 5: one file per macro, as in Go
    name_test.rb, doc_test.rb, member_list_test.rb,
    metadata_table_test.rb, value_table_test.rb, value_test.rb
  fixtures_test.rb        end-to-end: fixture models through service + Asciidoctor
```

Runner: `bundle exec rake test` (Rakefile with Rake::TestTask).

Rules carried over from the Go suite (§8):

- **Fixtures are shared, not copied**: the models in `../testdata/<case>/`
  serve both suites; their `//` notes document expected output for each.
- **`servicetest.rb`** answers the suite's service address:
  `ENV['SYSML_PUBLISH_TEST_API']` when set, else spawn/build a sysml-grpc
  (the logic `service.rb` provides for `-api local`); one service per test
  process, killed with it. No service obtainable → skip, naming the reason.
- **Real stack, no mocks**: fixture models parsed by a real sysml-grpc,
  rendered by real Asciidoctor. The views tests run `dot` and skip when it
  is not on PATH.
- Go idioms translate: `t.Context()` → ensure/Minitest.after_run cleanup;
  table-driven cases → named arrays of cases; `reflect.DeepEqual` →
  `assert_equal` on exact lists, never counts or loose substrings; assert
  exact warning lines; after writing a test for a rule, break the rule once
  and see the test fail.
## Status (December 2026)

- **Done and committed: the Go implementation is removed and this tree is
  the repository root** (was `ruby/`); README, AGENTS.md, Dockerfile,
  requirements.org and docs/example now speak Ruby. The suite runs from
  the root: 154 runs, 1218 assertions, 0 failures, 0 errors, 0 skips.
- **Stages 0–5: implemented and committed.** The Minitest suite covers
  them (`bundle exec rake test` at the root): config and TOML, CLI usage
  errors and precedence, the tree's paths and hrefs, the core macros
  through the real service, and the site's pages and write rule.
- **Stage 6: implemented and committed, one macro per commit.** The rep
  macros (`sysml-rep`, `sysml-rep::`), the requirement relationship
  macros (`sysml-derived-from`, `sysml-derives`, `sysml-satisfied-by`,
  `sysml-satisfies`, `sysml-assumptions`, over a shared `req_index`),
  the interconnection macros (`sysml-iface-ends`, `sysml-ifaces`, over
  `connections.rb` and the connection index), `sysml-fig` (the Mermaid
  interconnection figure), `sysml-view` with `Views::InProcess`
  (RenderView through the Service; dot laid out with Graphviz, a table
  view as a table, mermaid/plantuml/d2/drawio as source) and
  `sysml-catalog` (a GridView's exposed elements as a filter-metadata
  table). Each carries its test over the Go suite's fixture
  (`test/<name>_test.rb`, the views renderer in `views_test.rb`), and
  the suite is green: 112 runs, 734 assertions, 2 skips (service
  unavailability, naming the reason). A registration-by-registration
  audit against `macros/*.go` finds every Go macro ported; the
  custom-macros API is dropped by decision (see Decisions).
- **Stage 7** (the example site, docs) is not started. `docs/example`
  regeneration and the remaining documentation are left.
- **Requirement coverage (December 2026): audited, every requirement
  has a test.** Each test carries a comment naming the requirement it
  pins, and the suite is green over the real stack: 152 runs, 1205
  assertions, 0 failures, 0 errors, 0 skips. The audit against
  requirements.org found and fixed seven bugs the tests then caught:
  SIGTERM was not trapped, so it killed the run at exit 143 (CLI-7);
  config-file problems exited 1 instead of 2 (CFG-2, CFG-5);
  Asciidoctor's messages were silently dropped — Ruby 3.4's Logger
  gives `@logdev` nil for `IO::NULL` (CLI-6); the CLI's views never
  reached `sysml-view`, and the first site with a figure died on a
  stale local in `mermaid_script` (MC-21, MC-25); the canonical URL
  named the wrong `escape_segment` and died with any `baseURL` set
  (CFG-5); the value-table's unnamed attribute rendered an empty
  no-value span (MC-34); and three bare `rescue UnknownNameError`
  clauses resolved against the wrong constant, hiding the user-facing
  message behind an `uninitialized constant` (MC-19). Covered by
  decision rather than a test: MC-20 (the custom-macros API is not
  ported — see Decisions), MC-6 (the macro reference is the shared
  `docs/macros.adoc`, a stage 7 item), PG-3 (the Ruby Asciidoctor
  replaces asciidoctorg by the plan), MC-1/MC-4 (pinned by every
  macro test) and PT-2 (every tree test is deterministic over the
  same model).
- **First-pass acceptance** is met except `docs/example`, which is a
  stage 7 item.

## Upstream quirks met in the port (candidates for AGENTS.md §13)

- **A textual representation owned by an unnamed element is not in the
  `instanceOf(TextualRepresentation)` query** (v0.13.0 service,
  December 2026). A model with `part { rep language "adoc" /* … */ }`
  answers the query without that representation; the Go tool shows the
  same behavior, so both tools give the anonymous part no page. Not yet
  investigated whether the rep is exported under another shape.

## Acceptance for the first pass (stages 0–5)

- `bin/sysml-publish` (Ruby) publishes `model/` end-to-end against
  `-api local` and produces a site structurally equivalent to the Go
  tool's for the core macros.
- The Minitest suite covers the stages above with the shared fixtures
  and skips (visibly) when no service can be obtained.
- The Go tree is untouched; no `replace` or build changes.
