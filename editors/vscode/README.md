# SysML Preview

A VS Code extension that previews the [sysml-publish](../../README.md) site
of a SysML v2 model beside the editor, and reports the model's errors and
warnings in the Problems panel.

In development — the phases are in [PLAN.md](../../PLAN.md). The
pipeline is running: `SysML: Preview Site` publishes the workspace's
model and serves the site on a port it picks (the live preview,
`-serve PORT`), `SysML: Stop Preview` and `SysML: Restart Preview`
manage the run, and the status bar shows its state.

The preview panel opens beside the editor once the site is served: the
page of the active editor's document, following the caret through the
site manifest (`site.json`, PT-7) — a file that documents several
elements changes page as the caret moves among them; a republish
re-syncs. `SysML: Reveal Current Page` points the panel at the active
document's page (or starts the preview first). The model's errors and
warnings land in the Problems panel: a successful publish shows that
publish's own warnings; a failed republish adds its model errors
beside the last good publish's warnings, since the published site
stays.

Settings:

- `sysml-preview.publishPath` — the `sysml-publish` launcher to run
  (default `bin/sysml-publish`, relative to the workspace; a bare name is
  found on PATH).
- `sysml-preview.api` — the `-api` value (default `local`: the run starts
  and stops a sysml-grpc service of its own).
- `sysml-preview.port` — the port the preview listens on (default `0`:
  pick a free one automatically).

Build: `npm install && npm run build` (esbuild bundles `src/extension.ts`
into `dist/extension.js`); `npm run typecheck` type-checks.

Packaging: `npm run package` builds and writes `sysml-preview-<version>.vsix`
in this folder — a local install (`Extensions: Install from VSIX…`) is the
way to use it; nothing is published to any marketplace (EX-4). The
`.vscodeignore` keeps the sources, the tests and the development
machinery out of the package: it carries `dist/`, the README, the
licence and the manifest.

Tests: `npm test` — unit tests in plain node (`npm run test:unit`: the
log parser, the manifest resolver), and integration over the real stack
(`npm run test:integration`: `@vscode/test-cli` opens the committed
`test-workspace`, runs the repo's launcher with `-api local`, and
checks the publish, the process-tree stop and the diagnostics). Without
a sysml-grpc on PATH or an OpenSysML checkout beside the repo, the
integration suite skips and says why. Results also land in
`test-results.json`.
