// The pipeline manager (EX-5, EX-6): it runs the publish loop the
// extension is built around — a WASM Ruby VM in this host publishes the
// workspace's model over the Connect surface to a sysml-grpc the
// extension starts itself, writes the site folder, and reports; the
// manager serves the site folder statically, watches the model for
// changes, parses the records the driver writes to stdout, and turns
// them into state and events for the status bar, the preview panel and
// the diagnostics. The record vocabulary and the publish rules are the
// command line's own (CLI-6, CLI-11): a failed republish keeps the
// published site and reports its model errors; only the first publish
// can fail the preview.
//
// A settings change is a restart: a fresh VM re-reads the ENV the way a
// restarted run re-reads its config file.

import * as fs from "fs";
import * as http from "http";
import * as net from "net";
import * as path from "path";
import * as vscode from "vscode";
import { LogRecord, parseRecord, rawLines } from "./log";
import { siteConfigFor } from "./manifest";
import { startService, SysmlService } from "./service";
import { startRendererBridge, RendererBridge } from "./rendererBridge";
import { startServer, Served } from "./serve";
import { startRuby, RubyRuntime } from "./wasm";

export type State = "stopped" | "starting" | "serving" | "failed";

export interface Listener {
  onState?(state: State, detail?: string): void;
  // onPublished fires when the site was (re)published: the manifest on
  // disk changed, and a host that syncs an editor should read it again
  // (PT-7: the host never caches).
  onPublished?(): void;
  // onRecords fires with every record the run's output carried;
  // diagnostics (Phase 4) maps them onto the model documents.
  onRecords?(records: readonly LogRecord[]): void;
}

// LinesKept is how many lines of the engine's output are kept for a
// failure message to show what went wrong.
const LinesKept = 1000;

// WatchEveryMs is the model watcher's poll interval, the command
// line's own (CLI-11): snapshot by mtime and size, so no file-events
// API is needed and editors that write atomically are seen whole.
const WatchEveryMs = 2000;

export class PipelineManager implements vscode.Disposable {
  private runtime?: RubyRuntime;
  private server?: Served;
  private bridge?: RendererBridge;
  private watch?: NodeJS.Timeout;
  private pumpTimer?: NodeJS.Timeout;
  private state: State = "stopped";
  private address?: string;
  private stopping = false;
  private generation = 0;
  private listeners: Listener[] = [];
  private lines: string[] = [];
  private publishing = false;
  private pendingPublish = false;
  private attempts = 0;
  private api = "";
  private service?: SysmlService;
  private serviceStartedAt = 0;
  private publishes = 0;
  private failedPublishes = 0;
  private readonly modelDirDefault: string;
  private readonly macrosDirDefault: string;

  constructor(
    // The extension's folder: the ruby assets (the wasm module, the
    // gems' Ruby sources, the tool's lib, the driver) live beside it.
    private readonly extensionPath: string,
    modelDirDefault = ".",
    macrosDirDefault = "macros",
  ) {
    this.modelDirDefault = modelDirDefault;
    this.macrosDirDefault = macrosDirDefault;
  }

  // on registers a listener; answers its disposable.
  on(l: Listener): vscode.Disposable {
    this.listeners.push(l);
    return new vscode.Disposable(() => {
      this.listeners = this.listeners.filter((x) => x !== l);
    });
  }

  get currentState(): State {
    return this.state;
  }

  // url is the address the preview serves the site on, or undefined
  // before the run reported it ("preview served", CLI-11).
  get url(): string | undefined {
    return this.address;
  }

  // start publishes the workspace's model and serves the site: the
  // engine boots (a VM per start, so a settings change is picked up),
  // the site folder is served, the first publish runs, and the model
  // watcher begins. A start while a preview is alive does nothing.
  async start(workspace: vscode.WorkspaceFolder): Promise<void> {
    if (this.runtime) {
      return;
    }
    const gen = ++this.generation;
    this.stopping = false;
    const cfg = vscode.workspace.getConfiguration("sysml-preview", workspace.uri);
    const grpcSetting = cfg.get<string>("sysmlGrpcPath") ?? "sysml-grpc";
    // The service is the extension's own (EX-5): started here, from the
    // setting's binary, stopped with the preview. It runs with
    // kernel-chosen ports and reports the address on its stdout.
    let service: SysmlService;
    const serviceStarted = Date.now();
    try {
      service = await startService(grpcSetting);
    } catch (e) {
      this.fail(`${message(e)}`);
      return;
    }
    if (gen !== this.generation) {
      await this.retireService(service);
      return;
    }
    this.service = service;
    this.api = service.address;
    this.serviceStartedAt = serviceStarted;
    // The service is the extension's own (EX-5); its start joins the
    // record stream (EX-8) — which binary, which address, how long it
    // took to report.
    this.emit("info", "service started", {
      address: service.address,
      binary: service.binary,
      duration: `${Date.now() - serviceStarted}ms`,
    });
    // The service is reached before anything boots, with plain http:
    // the extension host's global fetch ends the host on a refused
    // connection (Electron's proxy handling), and a dead service would
    // otherwise surface as exactly that. Any HTTP answer — even the
    // 404 a GET of / carries — means something serves the address;
    // Connect needs no more before the model's first read.
    if (!(await serviceAnswers(this.api))) {
      await this.retireService(service);
      const tail = service.logTail();
      this.fail(
        `the SysML service the extension started at ${this.api} answers nothing` +
        (tail ? `: ${tail}` : ": nothing serves the address"),
      );
      return;
    }
    let port: number;
    try {
      port = await resolvePort(cfg.get<number>("port") ?? 0);
    } catch (e) {
      this.fail(`no free port for the preview: ${message(e)}`);
      return;
    }
    const modelDir = cfg.get<string>("modelDir") ?? this.modelDirDefault;
    const macrosDir = cfg.get<string>("macrosDir") ?? this.macrosDirDefault;
    const siteConfig = siteConfigFor(workspace);
    const siteDir = path.join(workspace.uri.fsPath, siteConfig.dir);

    // The renderer bridge (EX-10): the host's loopback server that runs
    // the two program renders the engine cannot. Its address travels to
    // the driver by ENV; the programs are the settings' (the CLI's
    // -dot and -drawio). The start joins the stream (EX-8, DEBUG).
    const bridgeStarted = Date.now();
    let bridge: RendererBridge;
    try {
      bridge = await startRendererBridge(cfg.get<string>("dotPath") ?? "dot",
                                         cfg.get<string>("drawioPath") ?? "drawio");
      this.emit("debug", "renderer bridge", { address: bridge.address, duration: `${Date.now() - bridgeStarted}ms` });
    } catch (e) {
      this.fail(`the renderer bridge failed to start: ${message(e)}`);
      await this.retireService(service);
      return;
    }
    if (gen !== this.generation) {
      await bridge.close();
      await this.retireService(service);
      return;
    }
    this.bridge = bridge;

    this.setState("starting");
    this.lines = [];
    this.address = undefined;
    let server: Served;
    const serverStarted = Date.now();
    try {
      server = await startServer(siteDir, port);
      // The server's start joins the stream (EX-8, DEBUG): the start's
      // steps are measured where they happen.
      this.emit("debug", "server started", { duration: `${Date.now() - serverStarted}ms` });
      if (gen !== this.generation) {
        await server.close();
        await this.closeBridge(bridge);
        await this.retireService(service);
        return;
      }
      this.server = server;
      const engineStarted = Date.now();
      const runtime = await startRuby(this.extensionPath, {
        workspace: workspace.uri.fsPath,
        api: this.api,
        modelDir,
        siteDir: siteConfig.dir,
        title: siteConfig.title,
        baseUrl: server.url,
        url: server.url,
        macrosDir,
        verbose: cfg.get<boolean>("verbose") ?? false,
        bridge: bridge.address,
      });
      if (gen !== this.generation) {
        runtime.dispose();
        await this.closeBridge(bridge);
        await this.retireService(service);
        return;
      }
      this.runtime = runtime;
      // The boot is the start's slowest step (the WASM instantiation):
      // its duration joins the stream (EX-8, DEBUG).
      this.emit("debug", "engine booted", { duration: `${Date.now() - engineStarted}ms` });
      // The driver's stdout lands in the runtime's records file; the
      // manager pumps it every WatchEveryMs (with the watcher) so the
      // records reach the listeners promptly without an events API.
      this.pumpTimer = setInterval(() => this.runtime?.pump((chunk) => this.chunk(chunk)), 250);
    } catch (e) {
      this.fail(`the engine failed to start: ${message(e)}`);
      await this.closeBridge(bridge);
      await this.retireService(service);
      return;
    }

    // The first publish decides whether the preview serves at all
    // (CLI-11's rule: only the first publish can fail the run).
    // The watcher's baseline is the state this publish reads, taken
    // before it runs: a file that appears afterwards — during the
    // publish or right after it — is a change the watcher reports,
    // not one a later snapshot absorbs.
    this.lastSnapshot = this.snapshotModel(workspace, modelDir);
    this.snapshotPlugins(workspace, macrosDir, this.lastSnapshot);
    this.attempts = 1;
    const ok = await this.runPublish(1);
    if (gen !== this.generation) {
      return;
    }
    if (!ok) {
      this.fail(this.failureDetail() ?? "publishing failed; nothing was written", false);
      return;
    }

    // The model watcher: every WatchEveryMs, the model files' snapshot;
    // a change republishes, the published site staying until a publish
    // replaces it (CLI-11). The plugins (EX-7) are watched with the
    // model: a change to them republishes the same way.
    this.watch = setInterval(
      () => void this.watchTick(workspace, modelDir, macrosDir),
      WatchEveryMs,
    );
  }

  // stop ends the preview: the server closes, the watcher stops, the
  // VM is let go, and the sysml-grpc the extension started (EX-5) is
  // stopped — it is the preview's own, not a shared external one; the
  // site it published stays on disk. Stopping a stopped preview does
  // nothing.
  async stop(): Promise<void> {
    if (!this.runtime && !this.server && !this.watch && !this.service) {
      return;
    }
    this.generation++;
    this.stopping = true;
    if (this.watch) {
      clearInterval(this.watch);
      this.watch = undefined;
    }
    if (this.pumpTimer) {
      clearInterval(this.pumpTimer);
      this.pumpTimer = undefined;
    }
    const server = this.server;
    this.server = undefined;
    if (server) {
      await server.close();
    }
    await this.closeBridge();
    this.runtime?.dispose();
    this.runtime = undefined;
    const service = this.service;
    this.service = undefined;
    await this.retireService(service);
    // The session's totals join the stream (EX-8): a long preview's
    // health is not left to counting records by hand.
    this.emit("info", "preview stopped", {
      publishes: this.publishes,
      failures: this.failedPublishes,
      duration: this.serviceStartedAt ? `${Date.now() - this.serviceStartedAt}ms` : "0ms",
    });
    this.address = undefined;
    this.api = "";
    this.serviceStartedAt = 0;
    this.publishes = 0;
    this.failedPublishes = 0;
    this.setState("stopped");
  }

  // closeBridge closes the renderer bridge and forgets it (EX-10): the
  // bridge's lifetime is the preview's, like the service's. The one a
  // caller names wins over the field — an early bail-out closes the
  // bridge before the field ever holds it.
  private async closeBridge(bridge?: RendererBridge): Promise<void> {
    const b = bridge ?? this.bridge;
    this.bridge = undefined;
    if (b) {
      await b.close();
    }
  }

  // retireService stops the service and reports the stop (EX-8): a
  // service the extension started is answered by a `service stopped`
  // record carrying how long it served, wherever it stops with the
  // preview.
  private async retireService(service?: SysmlService): Promise<void> {    if (!service) {
      return;
    }
    const served = this.serviceStartedAt ? Date.now() - this.serviceStartedAt : 0;
    await service.stop();
    this.emit("info", "service stopped", { duration: `${served}ms` });
  }

  // restart stops the preview and starts a fresh one — the way the
  // preview picks up a settings or config change, which a VM reads
  // once at boot.
  async restart(workspace: vscode.WorkspaceFolder): Promise<void> {
    await this.stop();
    await this.start(workspace);
  }

  dispose(): void {
    void this.stop();
  }

  private setState(state: State, detail?: string): void {
    this.state = state;
    for (const l of this.listeners) {
      l.onState?.(state, detail ?? this.address);
    }
  }

  private fail(detail: string, record = true): void {
    // The extension's own failures join the record stream (EX-8) —
    // except where the driver already logged the failure's record (a
    // publish that returned false logged `publishing failed` or
    // `republishing failed`): one record per error (CLI-6).
    if (record) {
      this.emit("error", "preview failed", { error: detail });
    }
    this.setState("failed", detail);
    void vscode.window.showErrorMessage(`SysML Preview: ${detail}`);
  }

  // emit is one record of the extension's own, through the same path
  // the engine's records take: the same NDJSON shape, the same
  // listeners, the failure detail's lines among them (EX-8).
  private emit(level: string, msg: string, keywords: Record<string, unknown>): void {
    this.line(JSON.stringify({
      level,
      time: new Date().toISOString().replace(/\.\d+Z$/, "Z"),
      msg,
      ...keywords,
    }));
  }

  // watchTick republishes when the watched files changed since the
  // last snapshot; a publish in progress defers one change to the next
  // tick.
  private async watchTick(workspace: vscode.WorkspaceFolder, modelDir: string, macrosDir: string): Promise<void> {
    const snapshot = this.snapshotModel(workspace, modelDir);
    this.snapshotPlugins(workspace, macrosDir, snapshot);
    const changed = this.changedFiles(snapshot);
    if (changed.length === 0) {
      return;
    }
    // The trigger is named (EX-8, DEBUG): what changed is what the
    // republish was about, five paths and a count when more did.
    this.emit("debug", "republish trigger", {
      files: changed.length,
      paths: changed.slice(0, 5),
    });
    if (this.publishing) {
      this.pendingPublish = true;
      return;
    }
    this.setState("starting");
    await this.runPublish(++this.attempts);
    if (!this.stopping) {
      // The failed republish keeps the published site and the preview
      // serving (CLI-11); the records carry the errors.
      this.setState("serving");
    }
  }

  // runPublish is one publish; reentrancy is guarded, a request that
  // arrives mid-publish runs after. It answers whether it succeeded.
  private async runPublish(n: number): Promise<boolean> {
    const runtime = this.runtime;
    if (!runtime) {
      return false;
    }
    // The service is reached again before every republish, with plain
    // http (the preflight's reason): the extension's own service that
    // died between publishes fails the attempt as a report, not a
    // crash — with the service's last words beside it (EX-8).
    if (n > 1 && !(await serviceAnswers(this.api))) {
      const tail = this.service?.logTail() ?? "";
      this.line(JSON.stringify({
        level: "warn", time: new Date().toISOString().replace(/\.\d+Z$/, "Z"),
        msg: "republishing failed; the published site stays (CLI-11)",
        error: `the SysML service at ${this.api} answers nothing` +
          (tail ? `: ${tail}` : "; restart the preview to start it again"),
      }));
      this.failedPublishes++;
      return false;
    }
    if (this.publishing) {
      this.pendingPublish = true;
      return !this.stopping; // the pending one will report
    }
    this.publishing = true;
    try {
      const ok = await runtime.publish(n);
      runtime.pump((chunk) => this.chunk(chunk)); // the records, promptly
      if (ok) {
        this.publishes++;
      } else {
        this.failedPublishes++;
      }
      return ok;
    } catch (e) {
      this.failedPublishes++;
      this.fail(`publishing failed: ${message(e)}`);
      return false;
    } finally {
      this.publishing = false;
      if (this.pendingPublish && !this.stopping) {
        this.pendingPublish = false;
        void this.runPublish(++this.attempts).then((ok) => {
          if (!this.stopping) {
            this.setState("serving");
          }
          void ok;
        });
      }
    }
  }

  // snapshotModel is the model files' mtime+size by relative path, the
  // walk ModelFolder reads (CLI-2: sorted, hidden skipped) — the same
  // rule the command line's watcher polls by.
  private snapshotModel(workspace: vscode.WorkspaceFolder, modelDir: string): Map<string, number> {
    const root = path.join(workspace.uri.fsPath, modelDir);
    const files = new Map<string, number>();
    const walk = (dir: string): void => {
      let entries: fs.Dirent[];
      try {
        entries = fs.readdirSync(dir, { withFileTypes: true });
      } catch {
        return; // no model folder yet: nothing to watch
      }
      for (const e of entries) {
        if (e.name.startsWith(".")) {
          continue;
        }
        const p = path.join(dir, e.name);
        if (e.isDirectory()) {
          walk(p);
        } else if (/\.(sysml|kerml)$/i.test(e.name)) {
          try {
            const st = fs.statSync(p);
            files.set(path.relative(workspace.uri.fsPath, p), st.mtimeMs * 4096 + st.size);
          } catch {
            // vanished between walk and stat: next tick sees it
          }
        }
      }
    };
    walk(root);
    return files;
  }

  // snapshotPlugins adds the watched plugins' stamps (EX-7): every .rb
  // under the plugins directory, keyed like the model's files, so a
  // plugin change republishes the way a model change does.
  private snapshotPlugins(workspace: vscode.WorkspaceFolder, macrosDir: string, into: Map<string, number>): void {
    if (!macrosDir || macrosDir === ".") {
      return;
    }
    const root = path.join(workspace.uri.fsPath, macrosDir);
    const walk = (dir: string): void => {
      let entries: fs.Dirent[];
      try {
        entries = fs.readdirSync(dir, { withFileTypes: true });
      } catch {
        return; // no plugins yet
      }
      for (const e of entries) {
        if (e.name.startsWith(".")) {
          continue;
        }
        const p = path.join(dir, e.name);
        if (e.isDirectory()) {
          walk(p);
        } else if (p.toLowerCase().endsWith(".rb")) {
          try {
            const st = fs.statSync(p);
            into.set(path.relative(workspace.uri.fsPath, p), st.mtimeMs * 4096 + st.size);
          } catch {
            // vanished between walk and stat: next tick sees it
          }
        }
      }
    };
    walk(root);
  }

  private lastSnapshot?: Map<string, number>;

  // changedFiles is the watched files that differ from the last
  // snapshot — the paths a republish trigger names (EX-8), bounded:
  // five names and a count when more changed at once. A first tick has
  // no last snapshot to differ from, and answers none.
  private changedFiles(now: Map<string, number>): string[] {
    const last = this.lastSnapshot;
    this.lastSnapshot = now;
    if (!last) {
      return [];
    }
    const changed: string[] = [];
    for (const [file, stamp] of now) {
      if (last.get(file) !== stamp) {
        changed.push(file);
      }
    }
    for (const file of last.keys()) {
      if (!now.has(file)) {
        changed.push(file);
      }
    }
    return changed;
  }

  // chunk is the engine's stdout: NDJSON records one line each, in the
  // command line's shape (CLI-6). Lines assemble across chunks; a
  // failure tail is kept raw.
  private chunk(text: string): void {
    this.buf += text;
    for (;;) {
      const i = this.buf.indexOf("\n");
      if (i < 0) {
        return;
      }
      const line = this.buf.slice(0, i);
      this.buf = this.buf.slice(i + 1);
      this.line(line);
    }
  }
  private buf = "";

  // line is one line of the engine's output: kept for a failure
  // message, parsed for records, and the run-shape records turned into
  // state and events — the same records a spawned run wrote to stderr.
  private line(line: string): void {
    this.lines.push(line);
    if (this.lines.length > LinesKept) {
      this.lines.splice(0, this.lines.length - LinesKept);
    }
    const r = parseRecord(line);
    if (!r) {
      return;
    }
    if (r.msg === "preview served" && typeof r.address === "string") {
      this.address = r.address;
      this.setState("serving");
    } else if (r.msg === "site published" || r.msg === "site republished") {
      for (const l of this.listeners) {
        l.onPublished?.();
      }
    } else if (r.level === "warn" && typeof r.msg === "string" && r.msg.startsWith("republishing failed")) {
      // The published site stays (CLI-11), so the state stays serving;
      // the user still hears why the site stopped following the model.
      void vscode.window.showWarningMessage(`SysML Preview: ${r.msg} ${r.error ?? ""}`.trimEnd());
    }
    for (const l of this.listeners) {
      l.onRecords?.([r]);
    }
  }

  // failureDetail is the last error record's message, what the
  // command line's own failure detail is.
  private failureDetail(): string | undefined {
    for (let i = this.lines.length - 1; i >= 0; i--) {
      const r = parseRecord(this.lines[i]);
      if (r && r.level === "error") {
        return typeof r.msg === "string" ? r.msg : undefined;
      }
    }
    return rawLines(this.lines).pop();
  }
}

// resolvePort answers a concrete port for the preview server: the
// setting's own when it is positive, else one the kernel just found
// free (a bind on port 0).
export function resolvePort(port: number): Promise<number> {
  if (Number.isInteger(port) && port > 0) {
    return Promise.resolve(port);
  }
  return new Promise((resolve, reject) => {
    const srv = net.createServer();
    srv.once("error", reject);
    srv.listen(0, "127.0.0.1", () => {
      const a = srv.address() as net.AddressInfo;
      srv.close(() => resolve(a.port));
    });
  });
}

// serviceAnswers is whether the address answers any HTTP request —
// a preflight the manager runs before the engine boots, with plain
// http so a dead address fails as a message, not a crash.
function serviceAnswers(api: string): Promise<boolean> {
  return new Promise((resolve) => {
    const req = http.get(`http://${api}/`, (res) => {
      res.resume();
      res.once("end", () => resolve(true));
    });
    req.setTimeout(5000, () => req.destroy(new Error("timeout")));
    req.once("error", () => resolve(false));
  });
}

function message(e: unknown): string {
  return e instanceof Error ? e.message : String(e);
}
