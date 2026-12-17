# Plans

The first version of this file planned the Ruby rewrite of the Go
implementation; that port is complete (stages 0–7, suite green, the Go
tree removed — the full plan text is in git history), and the running
architecture it produced is documented in AGENTS.md. This file now
holds the plans in progress and their investigations.

## Status (December 2026)

- **The port is done**: every requirement has a test over the real
  stack, `docs/example` is regenerated and linked from the README, and
  the macro reference (`docs/macros.adoc`) is current.
- Since the December coverage audit: the structured observability work
  (CLI-6 — read totals, slow-read records, the service-ready record,
  macro warnings as records), the Docker image, and the live preview
  (`-serve PORT`, CLI-11) are implemented, tested, and committed
  (`0084006`).
- Suite at tip: 184 runs, 1473 assertions, 0 failures, 0 errors,
  0 skips.

## Upstream quirks met in the port (candidates for AGENTS.md §13)

- **A textual representation owned by an unnamed element is not in the
  `instanceOf(TextualRepresentation)` query** (v0.13.0 service,
  December 2026). A model with `part { rep language "adoc" /* … */ }`
  answers the query without that representation; the Go tool shows the
  same behavior, so both tools give the anonymous part no page. Not yet
  investigated whether the rep is exported under another shape.

## VS Code extension (planned)

A thin VS Code extension around the existing pipeline — `-serve` (CLI-11)
is the preview engine; the extension is a launcher, a sync layer, and a
diagnostics surface. Agreed decisions (December 2026):

- **Embedded webview panel** (an `<iframe>` on the local preview server,
  as the Live Preview extension does — the site's relative links,
  `sort.js`/`sidebar.js`/Mermaid and localStorage-persisted sidebar state
  just work), not the Simple Browser tab.
- **Editor→preview sync**, via a machine-readable manifest (Phase 0
  below), not a thin wrapper.
- **Diagnostics in the Problems panel**, parsed from `-log-format json`
  records.
- **Home: `editors/vscode/` in this repo**, published separately; and —
  per amendment — **no Marketplace publishing for now** (local install /
  unpacked; `vsce package` stays as a build step).

Architecture:

```
editors/vscode/
  ├─ PipelineManager  spawns bin/sysml-publish -api local -serve PORT -log-format json
  │                   owns the process tree, picks a free port, parses NDJSON records
  ├─ PreviewPanel     webview (retainContextWhenHidden), <iframe src="http://localhost:PORT/">
  │                   sync = point the iframe at the active document's page
  ├─ Diagnostics      log records → DiagnosticCollection on the .sysml files
  └─ StatusBar        starting → serving → republishing → error; stop/restart
```

Commands: `SysML: Preview Site`, `SysML: Stop Preview`, `SysML: Restart
Preview`, `SysML: Reveal Current Page`. Settings: `sysml-preview.publishPath`
(default: workspace `bin/sysml-publish`, else PATH), `sysml-preview.api`
(default `local`), `sysml-preview.port` (0 = auto — the extension binds a
socket to find a free port and passes the concrete number, so CLI-11's
port-0 refusal stays). Activation is lazy (`workspaceContains:
sysml-publish.toml`, `workspaceContains: bin/sysml-publish`, `onCommand`).

Phases:

0. **Ruby side: the site manifest** *(done, December 2026, PT-7)* — a
   successful publish writes `site.json` beside the marker:
   `{generatedAt, landing, pages: [{element, name, href, file, line}]}`,
   `file`/`line` from the same `Sources` machinery that locates macro
   warnings (MC-19), present only when the body was found. Tested over
   the real stack (`site_test`).
1. **Scaffold** *(done, December 2026)* — `editors/vscode/`, TypeScript
   + esbuild (`npm run build`, `npm run typecheck`); the four commands
   and the three settings above; lazy activation
   (`workspaceContains`, `onCommand`).
2. **Pipeline manager** *(done, December 2026)* — `src/pipeline.ts`
   spawns `bin/sysml-publish … -serve PORT -log-format json` (a port the
   manager binds to find, so CLI-11's port-0 refusal stays); stop kills
   the process tree (detached group on POSIX, `taskkill /T` on
   Windows), so the `-api local` service dies with the run; status-bar
   state (starting → serving → failed); NDJSON records → typed events
   (`onState`, `onPublished` on `site published`/`site republished`,
   `onRecords` for diagnostics).
3. **Preview panel + sync** *(done, December 2026)* — webview with
   `retainContextWhenHidden`; an iframe on the served URL (as Live
   Preview does — the site's relative links and scripts work inside
   it); sync = the active editor's document + caret resolved through
   the manifest (`resolvePage`: the greatest representation line at or
   before the caret in the same file, first in tree order among
   equals — several pages share a location when they show one
   inherited representation); the panel re-syncs after each `site
   published`/`site republished` (a cache-busting reload). Caret-level
   scroll inside a page needs a site-side hook, deferred.
4. **Diagnostics** *(done, December 2026)* — `src/diagnostics.ts`
   maps the run's records onto the model documents: `model error`
   (error) and `model warning`/macro warnings (warnings) at their
   `file:line` (`location` for macro warnings, the service's
   `file:line:col:` text for diagnostics), resolved against the
   workspace. A successful publish replaces the shown warnings with
   its own; a failed republish adds its model errors and keeps the
   last good publish's warnings — the same rule the site follows (the
   published site stays). A warning with no location (MC-19's
   unlocatable macro) is left off: no document to put it on.
5. **Tests** *(done, December 2026)* — unit tests in plain node
   (`test/unit/`, mocha, bundled by `esbuild.test.mjs`) for the log
   parser and the manifest resolver; integration over the real stack
   (`test/extension.test.js` via `@vscode/test-cli`, against the
   committed `test-workspace` and the repo's launcher): preview
   publishes and serves and stop takes the process tree down
   (`-api local`'s service with it), and a broken model adds its
   errors to Problems while the published site stays. A run without
   anything to obtain skips naming the reason (the `Servicetest.api`
   rule); the JSON reporter writes `test-results.json`, since this
   host swallows the spec output. Tests found two CLI bugs, fixed
   with their pinning tests: `-log-format` never parsed (hyphenated
   flag names did not normalize to their underscore keys), and the
   JSON formatter double-inspected string keywords, so every string
   keyword's value carried literal quote marks.
6. **Docs & packaging** *(done, December 2026)* — README section, the
   extension's own README, AGENTS.md §3/§5.6, requirements EX-1..4,
   and `npm run package` (vsce, `--no-dependencies`; the `.vscodeignore`
   keeps the sources and tests out) — a local `.vsix` only, no
   marketplace (EX-4).

Known constraints: users need Ruby 3.4 + `bundle install` (or the
Docker image) unless the WASM route below is pursued; diagnostic
locations are text-matched (OpenSysML gives no positions, §13); the
extension re-reads the manifest after each `site published`/`site
republished` record, never caches.

## WASM spikes (December 2026)

Question: can the publisher ship embedded in WASM so users need no Ruby
at all? (OpenSysML stays external — a native binary or the user's own
service.) Two spikes, both passed; everything ran in scratch folders,
the repo untouched.

**Spike 1 — Connect wire semantics (the decision gate): passed.** The
blocker for WASM Ruby is the two native gems (`grpc`, `google-protobuf`).
The escape: the service also serves **Connect** (AGENTS.md §2), plain
HTTP + JSON — which is what the *original Go client* spoke, so a Connect
twin is a return to the Go design, not a novelty. A probe client built
on **`connectrpc-ruby`** (unofficial, MIT, v0.5.1, active; core gem has
**zero runtime dependencies**, pure-stdlib Net::HTTP client, and two
pluggable seams — a *binding* for message encode/decode and a
*transport* — was diffed against the repo's real gRPC client over the
same model: **21/22 probes byte-identical** (ParseSources/diagnostic
spans, Query all+filtered, ElementProperties incl. two-docs and
positional ids, Evaluate int/rational/quantity/string/bool/errors,
RenderView diagram+table forms, capabilities); the one diff was probe
error-wording, not the wire — `client.rb`'s
`error.include?("not found")` rule matches the Connect error text too.
A hash-based binding (messages as plain Ruby hashes, no protobuf) works
against the live service. Confirmed protojson rules for the twin:
int64 arrives as **JSON strings** (`int_value`, `instance_id`,
`int_magnitude`); empty/unset strings are **omitted → `nil`** (normalize
with `.to_s`); oneof by field name; enums as full names;
`map<string,string>` → object; `10 [km/h] * 2` fails identically on both
wires. Search result: no official Ruby Connect implementation exists
(open discussion only); the unofficial gem is the one usable library.

**Spike 2 — Ruby in WASM: passed, with sizes.** The prebuilt ruby.wasm
3.4 module boots under wasmtime, Asciidoctor converts, and the
connectrpc client require-chain loads fully — `client.rb` requires its
Net::HTTP transport lazily, so a custom fetch transport (the WASM plan)
never touches `socket`, which the module lacks. Measured sizes:

| Component | Raw | Gzipped |
|---|---|---|
| ruby.wasm full module (Ruby 3.4.1) | 34 MB | 11.0 MB |
| ruby.wasm minimal profile | 24 MB | 9.0 MB |
| asciidoctor lib | 708 KB | 179 KB |
| connectrpc core lib | 323 KB | 82 KB |
| app `lib/` code | ~350 KB | ~100 KB |
| `assets/` (mermaid + fonts; site payload, not executed) | 9.4 MB | ~5.5 MB |
| **Extension payload, code only** | — | **≈ 11.4 MB** |
| **Extension payload, with site assets** | — | ≈ 17 MB |

Build obstacles (understood, non-blocking): the custom trimmed build
compiles Ruby 3.4.1 from source and fails in the openssl ext against a
newer host OpenSSL (`ASN1_BIT_STRING` opacity — an upstream pinning
quirk); the minimal profile drops too much (`monitor`, `socket`) and
saves only ~2 MB gzipped — the Ruby core (~9 MB gz) is the floor.

**Verdict:** feasible at ~11–12 MB gzipped extension payload with zero
Ruby for users — my earlier ~4–5 MB estimate was optimistic (that band
needs stdlib trimming the current builder cannot produce). Both
load-bearing risks are retired: Connect semantics and the WASM runtime.

**Open items (awaiting a decision):**
- The Connect `client.rb` twin (same six-call interface over
  connectrpc-ruby core + hash binding; Net::HTTP on CRuby, fetch
  transport in WASM). Spike 1's probe is most of the code; the native
  CRuby path could adopt it too, dropping both native gems everywhere.
- The fetch transport under Node's `@ruby/wasm-wasi` (spikes ran under
  wasmtime; Node 26 is the extension host's runtime).

## WASM pipeline (in progress, December 2026)

Decision (December 2026): the extension runs the pipeline in-process
under WASM Ruby; the sysml-grpc service stays external — the user names
it by address. Both spike open items are now built and proven:

- **The Connect client twin** (`connect_client.rb`, DS-5) — committed:
  the same six RPCs with Client's interface and answers, hash binding,
  compared answer for answer against the gRPC client over the fixtures
  (test/connect_client_test.rb). Refusals surface as one class
  (`Client::CallError`), the read layer's rescues retargeted. The CRuby
  path could adopt it and drop both native gems (not done — the CLI
  keeps gRPC as its default).
- **The fetch transport** under Node's `@ruby/3.4-wasm-wasi` —
  committed, proven by a scratch harness (Node 26, the extension host's
  runtime) driving all six RPCs through it against a real service, and
  then a **full publish** (model → tree → Asciidoctor → site files
  through WASI): byte-identical to the CRuby publish of the same
  fixture, `site.json` apart from its timestamp. 7 pages in 0.75–1.3 s.
  The interop rules the harness pinned are written into the transport's
  head (evalAsync for awaits; `JS.eval` for constructors; the options
  object crosses as one JSON document through a globalThis bridge — a
  JS::Object property value does not survive, which silently dropped
  Headers, 415 on the wire).

WASM load requirements the harness exposed (all fixed in the code):
`client.rb` carries no top-level `require "grpc"` (the generated stubs
carry it; its `Sysml::` calls are all inside stub-calling methods);
`connect_client` requires the gem's client chain, not the umbrella
(the umbrella's server side needs socket); `connect_client` requires
`client.rb`, and `client.rb` requires `errors.rb` — both were missing
and only full loads masked them. The WASM module is the npm package's
own `ruby+stdlib.wasm` (34 MB raw, ~11 MB gz, matched ABI, the `js` gem
included); the spike's ruby_full.wasm mismatches the current package's
ABI. Ruby's stdout under `vm.eval` is buffered until exit — the
extension's record capture must read a `$stdout.sync` stream or plumb
its own write handler.

Remaining for the extension (W2): the in-process pipeline behind the
existing State/events surface (records as NDJSON in the CLI-6 shape,
captured from the WASI stdout), a Node static server for the site
folder (replacing WEBrick's `-serve` role), the mtime/size watcher, and
the universal `.vsix` packaging (ruby.wasm + asciidoctor + connectrpc +
`lib/`).

## The extension's WASM engine (December 2026)

W2 is built and proven over the real stack (EX-5, EX-6): the extension
runs the publish loop in-process — `ruby/pipeline.rb` (the driver,
holding the CLI-11 publish rules and the CLI-6 record vocabulary),
`src/wasm.ts` (one VM per start, `/workspace` and `/app` preopened,
settings by ENV, records captured through a records file Node's WASI
stdout fd writes to, tailed by the manager), `src/serve.ts` (the
static server), and the manager's watcher (the CLI's mtime+size
snapshot, 2 s). `npm run assets` assembles `ruby/` (the npm package's
own wasm — 29 MB, matched ABI; the gems from `vendor/bundle`; the
tool's `lib/`); the packaged `.vsix` carries it. The integration test
runs it in a real VS Code: publish → serve → manifest → landing and
page 200 → stop closes the server while the external service and the
site stay; a broken model lands in Problems while the published site
stays. Both tests pass in ~13 s.

Lessons pinned (AGENTS.md §5.6):
- **Node's WASI takes fd numbers for stdout** — capture goes through a
  temp records file the manager tails. A `consolePrinter` overlay
  cannot work: Ruby writes to stdio during boot, before the overlay
  can learn the instance's memory.
- **The extension host's `fetch` is Electron's**, and its proxy
  handling ends the host on a refused connection. The service is
  preflighted with plain `node:http` before the boot and before every
  republish; the integration test's probes use `node:http` too.
- The trap in the tests' service helper may only `exit`: the stop
  lambda cannot run inside a trap context, and `Service.start`'s
  at_exit does the stop.
- The preopen set is load-bearing: `/workspace` (the model) and `/app`
  (the extension's bundled lib and gems, the driver's load paths).

What remains (W3/W4): the `.vsix` size check with the full payload,
and the docs pass (the extension README's settings section, the root
README's editor section).

## The packaged artifact (December 2026)

W3 is verified: `npm run package` builds, assembles the Ruby side, and
writes `sysml-preview-0.2.0.vsix` — 166 files, 14.56 MB compressed
(the WASM module 30.6 MB raw among them, Asciidoctor, Connect, the
tool's `lib/` with the site assets it writes, the driver, the built
`dist/`). The `.vscodeignore` keeps the sources, tests and development
machinery out. The artifact is under test, not just the dev source:
`SYSML_PREVIEW_VSIX=… npx vscode-test` installs the `.vsix` into the
downloaded VS Code and runs the same integration tests against it —
both pass (~12 s), so the self-contained package previews a model with
nothing installed but the package itself and the external service.

## The workspace's plugins, and the title's blank line (December 2026)

W4 closes with EX-7: the engine loads the workspace's own Ruby macros.
The driver reads every `.rb` under `SYSML_MACROS_DIR` (the
`sysml-preview.macrosDir` setting, default `macros`), sorted, and hands
the files to `Site.render(macros:)` — the same machinery the CLI's
`-macros` runs (CLI-10, MC-35), so a plugin's `block`/`inline`
registration behaves like a built-in's: a failure mid-render is a
placeholder and a warning (MC-19), a file that raises fails the publish
named by the file. The watcher watches the plugins with the model
(mtime+size snapshot), a plugin change republishes, and a failed
republish keeps the served site with a warning toast. Each publish
logs a `macros loaded` record with the file count.

The integration suite's third test pins it: a plugin's macro renders on
the Wheel page, a broken plugin fails the republish while the site
stays, removing it rebuilds. All three pass in ~25 s.

While bringing it up, a pre-existing data-loss bug surfaced (PG-11) —
found because the plugin test's model writes the macro directly under
the rep's `= Wheel page` line, and the page rendered the macro away
silently, in CRuby and WASM alike (it was never engine-specific; the
bare `Asciidoctor.convert` checks that "worked" had no title line).
Asciidoctor's header parse reads the line after a doctitle as the
header's author metadata — its own revision check matches nearly every
line, so it could not be spared — and swallowed a macro or paragraph
written there. The renderer now inserts the blank line the header
needs (`Renderer#body_of`), and `Sources#inserted` moves the warning
lines back so locations stay exact (MC-19). (Dropped later — see the
changelog of December 2026: the requirement is gone, the renderer
inserts nothing, and a line directly under the title is Asciidoctor
header metadata again.)

Lessons pinned:
- **A plugin macro's `call.element` is `Macros::Element(id,
  qualified_name)`** — no `.name`; a plugin reads
  `call.element.qualified_name` (the positional name for an unnamed
  element). The integration test's plugin uses the block form:
  `block("greeting") do |call| Asciidoctor::Block.new(call.parent,
  :paragraph, source: …) end`.
- **`copy-assets` copies the whole `lib/`** — the top-level
  `lib/sysml_publisher.rb` (the full loader) was missing from the
  extension's `ruby/lib`, which a plugin that requires it would hit.
- **The integration tests run `dist/extension.js`** — the esbuild
  bundle, and `test:integration` did not rebuild it. A change to
  `src/` alone ran stale code, which cost an afternoon of "the
  extension behaves differently from the repro". `test:integration`
  now runs `npm run build` before `vscode-test`.
