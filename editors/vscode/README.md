# SysML Preview

A VS Code extension that previews the [sysml-publish](../../README.md) site
of a SysML v2 model beside the editor, and reports the model's errors and
warnings in the Problems panel.

In development — the phases are in [PLAN.md](../../PLAN.md). This first
phase runs the pipeline: `SysML: Preview Site` publishes the workspace's
model and serves the site on a port it picks (the live preview,
`-serve PORT`), `SysML: Stop Preview` and `SysML: Restart Preview` manage
the run, and the status bar shows its state.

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
