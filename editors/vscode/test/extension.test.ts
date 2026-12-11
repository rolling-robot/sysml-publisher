// The extension over the real stack (EX-5, EX-6; the Servicetest
// rule): the WASM engine publishes this workspace's small model
// (test-workspace/model) through an external sysml-grpc the suite
// starts and stops, the extension serves the site folder, and the
// tests drive it by command — publish and serve, then stop, which
// closes the server and the VM while the external service stays; and
// a broken model must land in the Problems panel while the published
// site stays (CLI-11's rule, the engine's own).
//
// Nothing to obtain a service from and the suite skips, naming the
// reason — the same rule Servicetest.api runs by.
import * as assert from "node:assert";
import * as cp from "child_process";
import * as fs from "fs";
import * as http from "http";
import * as net from "net";
import * as path from "path";
import * as vscode from "vscode";

// REPO is the checkout the service helper runs in: the compiled test
// is out/test/extension.test.js, four levels under the repo root.
const REPO = path.resolve(__dirname, "..", "..", "..", "..");

// WS is the test workspace; it is set when the host opens it, so the
// derived paths are read lazily.
const workspace = () => vscode.workspace.workspaceFolders![0];
const site = () => path.join(workspace().uri.fsPath, "site");
const manifest = () => path.join(site(), "site.json");

let serviceProc: cp.ChildProcess | undefined;
let serviceApi = "";

// startService runs the repo's own service-start logic (the CLI's -api
// local, Service.start): one sysml-grpc, its address on stdout, stopped
// by SIGTERM. The service is the tests' external one — the extension
// never owns it.
async function startService(): Promise<string> {
  const proc = cp.spawn("bundle", ["exec", "ruby", "-Ilib", "editors/vscode/test/service_start.rb"], {
    cwd: REPO,
    stdio: ["ignore", "pipe", "pipe"],
  });
  const stderr: string[] = [];
  proc.stderr!.setEncoding("utf8");
  proc.stderr!.on("data", (chunk: string) => stderr.push(chunk));
  const address = await new Promise<string>((resolve, reject) => {
    const timer = setTimeout(() => reject(new Error(`the service helper was slow to answer: ${stderr.join("")}`)), 60000);
    proc.stdout!.setEncoding("utf8");
    proc.stdout!.once("data", (chunk: string) => {
      clearTimeout(timer);
      resolve(chunk.trim());
    });
    proc.once("exit", (code) => reject(new Error(`the service helper exited (${code}): ${stderr.join("").slice(0, 400)}`)));
  });
  serviceProc = proc;
  return address;
}

// freePort is a port the kernel just found free, for the port setting.
async function freePort(): Promise<number> {
  return new Promise((resolve, reject) => {
    const srv = net.createServer();
    srv.once("error", reject);
    srv.listen(0, "127.0.0.1", () => {
      const a = srv.address() as net.AddressInfo;
      srv.close(() => resolve(a.port));
    });
  });
}

// probe answers the status a GET of url carries, or "refused" when the
// connection is refused (the server's absence). Plain http, not the
// global fetch: the extension host's fetch is Electron's, whose proxy
// handling on a refused connection ends the host.
async function probe(url: string): Promise<number | "refused"> {
  return new Promise((resolve) => {
    const req = http.get(url, (res) => {
      res.resume();
      res.once("end", () => resolve(res.statusCode ?? 0));
    });
    req.once("error", (e: NodeJS.ErrnoException) => {
      req.destroy();
      resolve(e.code === "ECONNREFUSED" ? "refused" : -1);
    });
  });
}

async function waitFor(what: string, ok: () => boolean | Promise<boolean>, ms = 180000): Promise<void> {
  const deadline = Date.now() + ms;
  while (!(await ok())) {
    if (Date.now() > deadline) {
      throw new Error(`timed out waiting for ${what}`);
    }
    await new Promise((r) => setTimeout(r, 500));
  }
}

suite("SysML Preview over the real stack", () => {
  suiteSetup(async function (this: Mocha.Context) {
    this.timeout(120000);
    let api: string;
    try {
      api = await startService();
    } catch (e) {
      console.log(`[test] no service: ${String(e).slice(0, 200)}`);
      this.skip();
      return;
    }
    serviceApi = api;
    console.log(`[test] service at ${api}`);
    let port: number;
    try {
      port = await freePort();
    } catch (e) {
      console.log(`[test] no port: ${String(e)}`);
      this.skip();
      return;
    }
    const cfg = vscode.workspace.getConfiguration("sysml-preview", workspace().uri);
    await cfg.update("api", api, vscode.ConfigurationTarget.Workspace);
    await cfg.update("modelDir", "model", vscode.ConfigurationTarget.Workspace);
    await cfg.update("port", port, vscode.ConfigurationTarget.Workspace);
  });

  suiteTeardown(async function (this: Mocha.Context) {
    if (this.currentTest?.state === "pending") {
      return; // the suite skipped; there is nothing to undo
    }
    const cfg = vscode.workspace.getConfiguration("sysml-preview", workspace().uri);
    await cfg.update("api", undefined, vscode.ConfigurationTarget.Workspace);
    await cfg.update("modelDir", undefined, vscode.ConfigurationTarget.Workspace);
    await cfg.update("port", undefined, vscode.ConfigurationTarget.Workspace);
    if (serviceProc?.pid) {
      try {
        process.kill(serviceProc.pid, "SIGTERM");
      } catch {
        // already gone
      }
    }
  });

  setup(() => {
    // A previous run may have left a broken model behind (a timed-out
    // test's finally does not run): the suite starts clean.
    fs.rmSync(site(), { recursive: true, force: true });
    fs.rmSync(path.join(workspace().uri.fsPath, "model", "bad.sysml"), { force: true });
    fs.rmSync(path.join(workspace().uri.fsPath, "macros"), { recursive: true, force: true });
  });

  teardown(async () => {
    fs.rmSync(path.join(workspace().uri.fsPath, "model", "bad.sysml"), { force: true });
    fs.rmSync(path.join(workspace().uri.fsPath, "macros"), { recursive: true, force: true });
    await vscode.commands.executeCommand("sysml-preview.stopPreview");
  });

  test("preview publishes and serves, and stop closes the server but not the service", async function () {
    this.timeout(300000);
    console.log("[test] test 1: issuing previewSite");
    const cfg = vscode.workspace.getConfiguration("sysml-preview", workspace().uri);
    const port = cfg.get<number>("port")!;
    const url = `http://127.0.0.1:${port}/`;

    await vscode.commands.executeCommand("sysml-preview.previewSite");
    await waitFor("the site manifest", () => fs.existsSync(manifest()));
    console.log("[test] manifest written");
    const m = JSON.parse(fs.readFileSync(manifest(), "utf8"));
    assert.ok(Array.isArray(m.pages) && m.pages.length > 0, "the manifest describes the site");
    // EX-2: the entries name the model's files as the workspace reads
    // them, so the sync resolves them.
    const located = m.pages.find((p: { file?: string }) => p.file !== undefined);
    assert.ok(located && !path.isAbsolute(located.file) && fs.existsSync(path.join(workspace().uri.fsPath, located.file)),
      `the manifest locates a page in the workspace (${JSON.stringify(located)})`);
    console.log("[test] manifest ok");

    // The site is served: the landing page and a page of it answer 200.
    await waitFor("the served landing page", async () => (await probe(url)) === 200, 30000);
    const pageUrl = `${url}${(m.pages[0] as { href: string }).href}`;
    assert.strictEqual(await probe(pageUrl), 200, "a page of the site is served");

    // The external service is untouched by the preview's own stop.
    await vscode.commands.executeCommand("sysml-preview.stopPreview");
    await waitFor("the server closed", async () => (await probe(url)) === "refused", 30000);
    console.log("[test] stopped, server closed");
    assert.ok(serviceProc?.pid && alive(serviceProc.pid), "the external service is still running");
    // The published site stays after a stop.
    assert.ok(fs.existsSync(manifest()), "the site the run published stays on disk");
  });

  test("a broken model adds its errors to Problems and keeps the published site", async function () {
    this.timeout(300000);
    const cfg = vscode.workspace.getConfiguration("sysml-preview", workspace().uri);
    const port = cfg.get<number>("port")!;
    const url = `http://127.0.0.1:${port}/`;

    await vscode.commands.executeCommand("sysml-preview.previewSite");
    await waitFor("the site manifest", () => fs.existsSync(manifest()));
    await waitFor("the served landing page", async () => (await probe(url)) === 200, 30000);

    const bad = path.join(workspace().uri.fsPath, "model", "bad.sysml");
    fs.writeFileSync(bad, "package Bad { part = }");
    const badUri = vscode.Uri.file(bad);
    try {
      await waitFor("the model's error in Problems", () => vscode.languages.getDiagnostics(badUri).length > 0);
      // The republish failed, so the published site — and its
      // manifest — stays as it was, and the preview keeps serving.
      assert.ok(fs.existsSync(manifest()), "the last good publish's site stays");
      assert.strictEqual(await probe(url), 200, "the preview keeps serving");
    } finally {
      fs.rmSync(bad, { force: true });
    }
    await waitFor("the site following the fixed model", () => {
      return vscode.languages.getDiagnostics(badUri).length === 0;
    }, 120000);
  });

  test("the workspace's plugins load, and a broken one fails the republish while the site stays", async function () {
    this.timeout(300000);
    const cfg = vscode.workspace.getConfiguration("sysml-preview", workspace().uri);
    const port = cfg.get<number>("port")!;
    const url = `http://127.0.0.1:${port}/`;

    // A plugin registers a macro of its own (MC-35's machinery, EX-7);
    // the model's representation uses it.
    const macrosDir = path.join(workspace().uri.fsPath, "macros");
    fs.mkdirSync(macrosDir, { recursive: true });
    fs.writeFileSync(path.join(macrosDir, "greet.rb"), [
      "# The test's plugin: a macro of the workspace's own.",
      'block("greeting") do |call|',
      '  Asciidoctor::Block.new(call.parent, :paragraph, source: "Hello from the plugin: #{call.element.qualified_name}")',
      "end",
    ].join("\n"));
    const model = path.join(workspace().uri.fsPath, "model", "p.sysml");
    const original = fs.readFileSync(model, "utf8");
    fs.writeFileSync(model, [
      "package P {",
      "  part def Wheel {",
      "    rep language \"adoc\" /* = Wheel page",
      "    greeting::[]",
      "    */",
      "  }",
      "}",
    ].join("\n"));
    try {
      await vscode.commands.executeCommand("sysml-preview.previewSite");
      await waitFor("the site manifest", () => fs.existsSync(manifest()));
      const wheelPage = path.join(site(), "P", "Wheel", "index.html");
      await waitFor("the plugin's macro on the Wheel page", () => {
        return fs.existsSync(wheelPage) && fs.readFileSync(wheelPage, "utf8").includes("Hello from the plugin: P::Wheel");
      });
      const t1 = JSON.parse(fs.readFileSync(manifest(), "utf8")).generatedAt;
      console.log("[test] the plugin's macro rendered");

      // A plugin that raises fails the publish, named by its file
      // (MC-35). The watcher sees the new file and republishes; the
      // failed attempt writes nothing, so the published site — its
      // manifest's stamp among it — stays exactly as it was (CLI-11).
      fs.writeFileSync(path.join(macrosDir, "bad.rb"), "raise \"broken on purpose\"");
      await new Promise((r) => setTimeout(r, 6000)); // past the watcher's ticks
      assert.strictEqual(JSON.parse(fs.readFileSync(manifest(), "utf8")).generatedAt, t1,
        "the failed republish wrote nothing");
      console.log("[test] the broken plugin kept the published site");

      // Fixing the plugin republishes: a new stamp, the macro still there.
      fs.rmSync(path.join(macrosDir, "bad.rb"), { force: true });
      await waitFor("the site rebuilt after the plugin is fixed", () => {
        return JSON.parse(fs.readFileSync(manifest(), "utf8")).generatedAt !== t1;
      }, 60000);
      assert.ok(fs.readFileSync(wheelPage, "utf8").includes("Hello from the plugin: P::Wheel"),
        "the working plugin's macro is still on the page");
    } finally {
      fs.writeFileSync(model, original);
      fs.rmSync(macrosDir, { recursive: true, force: true });
    }
    // The fixed workspace republishes clean.
    await waitFor("the site following the fixed workspace", () => {
      const m = fs.existsSync(manifest()) && JSON.parse(fs.readFileSync(manifest(), "utf8"));
      return m && m.pages.every((p: { href: string }) => {
        const html = fs.readFileSync(path.join(site(), p.href), "utf8");
        return !html.includes("Hello from the plugin");
      });
    }, 120000);
  });
});

// alive is whether a process answers signal 0.
function alive(pid: number): boolean {
  try {
    process.kill(pid, 0);
    return true;
  } catch {
    return false;
  }
}
