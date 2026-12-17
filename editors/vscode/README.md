# SysML Preview

A VS Code extension that previews the [sysml-publish](../../README.md) site
of a SysML v2 model beside the editor, and reports the model's errors and
warnings in the Problems panel.

The engine is self-contained (EX-5): the extension runs the publisher
in-process, under WASM Ruby — the tool's own Ruby modules, Asciidoctor
and the Connect client are bundled in the package — so the machine
needs no Ruby, no gems and no launcher. What the machine does need:

- **The sysml-grpc binary**: the extension starts it itself when the
  preview starts, from the binary the `sysmlGrpcPath` setting names
  (default: `sysml-grpc` from `PATH`), and stops it when the preview
  stops — point the setting at a `sysml-grpc` built from the OpenSysML
  repository (a Go toolchain, where you build it), and the extension
  runs it where the model is parsed.
- **Graphviz `dot`** for `sysml-view`'s default renderer, named by
  `dotPath` (default: `dot` from `PATH`); on Ubuntu install the `neato`
  layout plugin beside it (`sudo apt install libgvplugin-neato-layout8`)
  — OpenSysML's view DOT asks for the `neato` layout, and Ubuntu splits
  Graphviz's plugins out of the base package. The root README's
  [renderers' dependencies](../../README.md#renderers-dependencies-optional)
  carry the same list for the command line.
- **draw.io's export** only for `renderer=drawio`, named by
  `drawioPath` (default: `drawio` from `PATH`); a machine without it
  shows the rendering's source, as the command line does. On a
  display-less machine wrap the export in `xvfb-run` and name the
  wrapper.

Everything else — mermaid, plantuml, d2 — needs no program.

`Sysml-Preview: Preview Site` publishes the workspace's model and serves the
site on a port it picks; `Sysml-Preview: Stop Preview` and `Sysml-Preview: Restart
Preview` manage the preview, and the status bar shows its state. The
preview panel opens beside the editor once the site is served: the page
of the active editor's document, following the caret through the site
manifest (`site.json`, PT-7) — a file that documents several elements
changes page as the caret moves among them; a republish re-syncs, and
the pane is never left stale: when no model editor resolves — the
preview itself in focus, say — the panel reloads the page it shows.
`Sysml-Preview: Reveal Current Page` points the panel at the active document's
page (or starts the preview first). The model's errors and warnings
land in the Problems panel: a successful publish shows that publish's
own warnings; a failed republish adds its model errors beside the last
good publish's warnings, since the published site stays (CLI-11's
rules, the engine's own).

Settings:

- `sysml-preview.sysmlGrpcPath` — the sysml-grpc the extension starts
  and stops with the preview: an absolute or workspace-relative path
  to the binary, or a name looked up on `PATH` (default
  `sysml-grpc`). The extension runs it with kernel-chosen ports and
  dials the address it reports; a binary it cannot find or start
  fails the preview with the reason.
- `sysml-preview.modelDir` — the model folder, relative to the
  workspace (default `.`: the workspace folder itself, every `.sysml`
  and `.kerml` file under it).
- `sysml-preview.macrosDir` — the directory of Ruby macro plugins,
  relative to the workspace (default `macros`): every `.rb` file in it,
  recursively and sorted, is evaluated with the macros' registry as
  its context, like the command line's `-macros` (MC-35). The macros
  run under WASM Ruby — pure Ruby that reads the model through `call`
  works; a file that raises fails the publish, named by the file; a
  macro that fails mid-render becomes a placeholder and a warning. A
  change to the files is picked up on the next publish.
- `sysml-preview.port` — the port the preview server listens on
  (default `0`: pick a free one automatically).
- `sysml-preview.verbose` — the engine's DEBUG records join the run's
  records when it is set (EX-8): which service served the run (its
  address, version and capabilities, ER-1), slow model reads, and each
  stage's and page's duration.
- `sysml-preview.dotPath` — Graphviz's dot command, which lays a dot
  rendering out as SVG: a path or a name looked up on PATH (the
  command line's `-dot`).
- `sysml-preview.drawioPath` — draw.io's export command, which draws a
  drawio rendering as SVG; a machine without draw.io shows the
  rendering's source, as the command line does (the command line's
  `-drawio`).
- The preview renders the model's views (EX-9, EX-10) as the
  published site does: the renderers that need no program (mermaid,
  plantuml, d2) render in the engine, the page's mermaid.js drawing
  the mermaid rendering; dot and drawio render through a renderer
  bridge the extension host runs — its `dot -Tsvg` and draw.io's
  export, the programs the `dotPath` and `drawioPath` settings name.

A `sysml-publish.toml` in the workspace sets the site folder and title
(`[site] dir`, `[site] title`) as the command line's config file does.

Build: `npm install && npm run build` (esbuild bundles `src/extension.ts`
into `dist/extension.js`); `npm run typecheck` type-checks. `npm run
assets` assembles the Ruby side into `ruby/` — the WASM module (the
`@ruby/3.4-wasm-wasi` package's own, matched ABI), the pure-Ruby gems
from the repo's `vendor/bundle` (asciidoctor, connectrpc), and the
tool's `lib/`; it needs a `bundle install` in the repo first.

Packaging: `npm run package` builds, assembles the Ruby side, and
writes `sysml-preview-<version>.vsix` in this folder — a local install
(`Extensions: Install from VSIX…`) is the way to use it; nothing is
published to any marketplace (EX-4). The `.vscodeignore` keeps the
sources, the tests and the development machinery out of the package;
the package carries `dist/`, `ruby/`, the README, the licence and the
manifest (tens of MB, the WASM module among them).

Tests: `npm test` — unit tests in plain node (`npm run test:unit`: the
log parser, the manifest resolver), and integration over the real
stack (`npm run test:integration`: `@vscode/test-cli` opens the
committed `test-workspace`, names the sysml-grpc binary the repo's
service_binary rule finds or builds by the `sysmlGrpcPath` setting,
and checks the publish, the serve, the diagnostics — and that the
service the extension started goes down with the preview — against
them). Without the binary obtainable — no sysml-grpc on PATH, no
OpenSysML checkout beside the repo — the integration suite skips and
says why. Results also land in `test-results.json`.

The packaged artifact itself is verified the same way:
`SYSML_PREVIEW_VSIX=$PWD/sysml-preview-<version>.vsix npx vscode-test`
installs the `.vsix` into the downloaded VS Code and runs the same
integration tests against the installed extension — the payload is
what is under test, not the dev source.
