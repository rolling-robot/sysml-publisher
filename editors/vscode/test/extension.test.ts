// The extension over the real stack (EX-1, EX-3; the Servicetest
// rule): the pipeline manager spawns the repo's launcher against this
// workspace's small model (test-workspace/model), the extension hosts
// it, and the tests drive it by command — publish and serve, then
// stop, which must take the whole process tree down (the run's own
// -api local sysml-grpc with it, CLI-9), and a broken model must land
// in the Problems panel while the published site stays (CLI-11).
//
// Nothing to run the model with — no sysml-grpc on PATH and no
// OpenSysML checkout beside the repo — and the suite skips, naming the
// reason.
import * as assert from "node:assert";
import * as cp from "child_process";
import * as fs from "fs";
import * as path from "path";
import * as vscode from "vscode";

// REPO is the checkout the launcher comes from: the compiled test is
// out/test/extension.test.js, four levels under the repo root.
const REPO = path.resolve(__dirname, "..", "..", "..", "..");
const LAUNCHER = path.join(REPO, "bin", "sysml-publish");

// WS is the test workspace; it is set when the host opens it, so the
// derived paths are read lazily.
const workspace = () => vscode.workspace.workspaceFolders![0];
const site = () => path.join(workspace().uri.fsPath, "site");
const manifest = () => path.join(site(), "site.json");

// serviceAvailable is the suite's skip rule: a sysml-grpc on PATH, or
// the OpenSysML checkout the tool builds one from ($OPENSYSML_DIR's
// default, beside the repo).
function serviceAvailable(): boolean {
  try {
    cp.execSync("command -v sysml-grpc", { shell: "/bin/sh", stdio: "ignore" });
    return true;
  } catch {
    return fs.existsSync(path.join(REPO, "..", "sysmlv2", "OpenSysML"));
  }
}

// pidsOf answers the pids whose command line matches a pattern — the
// publish run's (`-serve PORT` is its own, nothing else's) and the
// service's.
function pidsOf(pattern: RegExp): string[] {
  try {
    const out = cp.execSync("pgrep -af sysml", { encoding: "utf8" });
    return out.split("\n").filter((l) => pattern.test(l)).map((l) => l.split(" ")[0]);
  } catch {
    return []; // pgrep answers 1 when nothing matches
  }
}

const publishPids = () => pidsOf(/bin\/sysml-publish .*-serve \d+/);
const servicePids = () => pidsOf(/sysml-grpc -port 0/);

async function waitFor(what: string, ok: () => boolean, ms = 180000): Promise<void> {
  const deadline = Date.now() + ms;
  while (!ok()) {
    if (Date.now() > deadline) {
      throw new Error(`timed out waiting for ${what}`);
    }
    await new Promise((r) => setTimeout(r, 500));
  }
}

suite("SysML Preview over the real stack", () => {
  suiteSetup(async function (this: Mocha.Context) {
    console.log("[test] suiteSetup: service available:", serviceAvailable(), "folders:", vscode.workspace.workspaceFolders?.length);
    if (!serviceAvailable()) {
      this.skip();
    }
    this.timeout(60000);
    const cfg = vscode.workspace.getConfiguration("sysml-preview", workspace().uri);
    await cfg.update("publishPath", LAUNCHER, vscode.ConfigurationTarget.Workspace);
    await cfg.update("api", "local", vscode.ConfigurationTarget.Workspace);
    await cfg.update("port", 0, vscode.ConfigurationTarget.Workspace);
  });

  suiteTeardown(async function (this: Mocha.Context) {
    if (this.currentTest?.state === "pending") {
      return; // the suite skipped; there is nothing to undo
    }
    const cfg = vscode.workspace.getConfiguration("sysml-preview", workspace().uri);
    await cfg.update("publishPath", undefined, vscode.ConfigurationTarget.Workspace);
    await cfg.update("api", undefined, vscode.ConfigurationTarget.Workspace);
    await cfg.update("port", undefined, vscode.ConfigurationTarget.Workspace);
  });

  setup(() => {
    // A previous run may have left a broken model behind (a timed-out
    // test's finally does not run): the suite starts clean.
    fs.rmSync(site(), { recursive: true, force: true });
    fs.rmSync(path.join(workspace().uri.fsPath, "model", "bad.sysml"), { force: true });
  });

  teardown(async () => {
    fs.rmSync(path.join(workspace().uri.fsPath, "model", "bad.sysml"), { force: true });
    await vscode.commands.executeCommand("sysml-preview.stopPreview");
  });

  test("preview publishes and serves, and stop takes the process tree down", async function () {
    this.timeout(300000);
    console.log("[test] issuing previewSite");
    await vscode.commands.executeCommand("sysml-preview.previewSite");
    console.log("[test] previewSite returned");
    await waitFor("the site manifest", () => fs.existsSync(manifest()));
    console.log("[test] manifest written");
    const m = JSON.parse(fs.readFileSync(manifest(), "utf8"));
    assert.ok(Array.isArray(m.pages) && m.pages.length > 0, "the manifest describes the site");
    console.log("[test] manifest ok,", publishPids().length, "publish pids,", servicePids().length, "service pids");
    assert.ok(publishPids().length > 0, "the publish run is alive");
    assert.ok(servicePids().length > 0, "the run's own sysml-grpc is alive");

    console.log("[test] stopping");
    await vscode.commands.executeCommand("sysml-preview.stopPreview");
    console.log("[test] stop issued");
    await waitFor("the whole process tree gone", () => publishPids().length === 0 && servicePids().length === 0);
    console.log("[test] tree gone");
    // The published site stays after a stop.
    assert.ok(fs.existsSync(manifest()), "the site the run published stays on disk");
  });

  test("a broken model adds its errors to Problems and keeps the published site", async function () {
    this.timeout(300000);
    await vscode.commands.executeCommand("sysml-preview.previewSite");
    await waitFor("the site manifest", () => fs.existsSync(manifest()));

    const bad = path.join(workspace().uri.fsPath, "model", "bad.sysml");
    fs.writeFileSync(bad, "package Bad { part = }");
    const badUri = vscode.Uri.file(bad);
    try {
      await waitFor("the model's error in Problems", () => vscode.languages.getDiagnostics(badUri).length > 0);
      // The republish failed, so the published site — and its
      // manifest — stays as it was.
      assert.ok(fs.existsSync(manifest()), "the last good publish's site stays");
      assert.ok(publishPids().length > 0, "the preview keeps serving");
    } finally {
      fs.rmSync(bad, { force: true });
    }
    await waitFor("the site following the fixed model", () => {
      const diags = vscode.languages.getDiagnostics(badUri);
      return diags.length === 0;
    }, 60000);
  });
});
