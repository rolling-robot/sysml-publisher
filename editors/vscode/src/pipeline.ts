// The pipeline manager (PLAN.md's Phase 2): it runs the publish loop the
// extension is built around — spawn the sysml-publish launcher with
// `-serve PORT -log-format json`, parse the NDJSON records the run
// writes to stderr, and turn them into state and events for the status
// bar, the preview panel and the diagnostics. Stop kills the process
// tree: the run may have started a sysml-grpc service of its own
// (-api local, CLI-9), and a preview that leaves a service behind is a
// leak, not a stop.

import * as cp from "child_process";
import * as fs from "fs";
import * as net from "net";
import * as path from "path";
import * as vscode from "vscode";
import { LogRecord, parseRecord, rawLines } from "./log";

export type State = "stopped" | "starting" | "serving" | "failed";

export interface Listener {
  onState?(state: State, detail?: string): void;
  // onPublished fires when the site was (re)published: the manifest on
  // disk changed, and a host that syncs an editor should read it again
  // (PT-7: the host never caches).
  onPublished?(): void;
  // onRecords fires with every record a line of the run's output
  // carried; diagnostics (Phase 4) maps them onto the model documents.
  onRecords?(records: readonly LogRecord[]): void;
}

// StopGrace is how long a SIGTERM'd process tree has to exit before
// SIGKILL, in ms.
const StopGrace = 2000;

// LinesKept is how many of the run's output lines are kept for a
// failure message to show what went wrong.
const LinesKept = 1000;

export class PipelineManager {
  private child?: cp.ChildProcess;
  private state: State = "stopped";
  private address?: string;
  private stopping = false;
  private listeners: Listener[] = [];
  private lines: string[] = [];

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

  // start spawns the publish loop for the workspace: the launcher from
  // the publishPath setting, with -api, -serve (a concrete port: the
  // extension binds port 0 to find a free one, so the CLI's port-0
  // refusal (CLI-11) stays) and -log-format json. The run's cwd is the
  // workspace folder, so its defaults — ./model in, ./site out — are
  // the workspace's. A start while a run is alive does nothing.
  async start(workspace: vscode.WorkspaceFolder): Promise<void> {
    if (this.child) {
      return;
    }
    const cfg = vscode.workspace.getConfiguration("sysml-preview", workspace.uri);
    let port: number;
    try {
      port = await resolvePort(cfg.get<number>("port") ?? 0);
    } catch (e) {
      this.fail(`no free port for the preview: ${message(e)}`);
      return;
    }
    const api = cfg.get<string>("api") || "local";
    const launcher = resolvePublishPath(workspace, cfg.get<string>("publishPath") ?? "bin/sysml-publish");
    if (launcher.err !== undefined) {
      this.fail(launcher.err);
      return;
    }

    this.setState("starting");
    this.stopping = false;
    this.address = undefined;
    this.lines = [];
    const args = ["-api", api, "-serve", String(port), "-log-format", "json"];
    // detached makes the run a process group leader, so a stop can take
    // the service it started with it (POSIX); Windows kills the tree by
    // id instead (killTree).
    const child = cp.spawn(launcher.path, args, {
      cwd: workspace.uri.fsPath,
      detached: process.platform !== "win32",
      stdio: ["ignore", "pipe", "pipe"],
    });
    this.child = child;
    this.pump(child.stdout);
    this.pump(child.stderr);
    child.once("error", (e) => {
      if (child === this.child) {
        this.fail(`starting ${launcher.path} failed: ${message(e)}`);
      }
    });
    child.once("close", (code, signal) => {
      if (child !== this.child) {
        return; // a restarted run closed the old one
      }
      this.child = undefined;
      if (this.stopping || code === 0) {
        this.setState("stopped");
      } else {
        this.fail(rawLines(this.lines).join("\n") || `${path.basename(launcher.path)} exited (${code ?? signal})`);
      }
    });
  }

  // stop ends the run and its process tree; the site it published
  // stays on disk. Stopping a stopped preview does nothing.
  async stop(): Promise<void> {
    const child = this.child;
    if (!child?.pid) {
      return;
    }
    this.stopping = true;
    this.child = undefined;
    killTree(child.pid);
    this.setState("stopped");
    await grace(child);
  }

  // restart stops the run, waits for it to be gone, and starts a fresh
  // one — the way the preview picks up a change to the config file or
  // the macros, which a run reads once.
  async restart(workspace: vscode.WorkspaceFolder): Promise<void> {
    await this.stop();
    await this.start(workspace);
  }

  private setState(state: State, detail?: string): void {
    this.state = state;
    for (const l of this.listeners) {
      l.onState?.(state, detail ?? this.address);
    }
  }

  private fail(detail: string): void {
    this.setState("failed", detail);
    void vscode.window.showErrorMessage(`SysML Preview: ${detail}`);
  }

  // pump reads one output stream of the run and hands its lines on.
  private pump(stream: NodeJS.ReadableStream | null): void {
    if (!stream) {
      return;
    }
    const buf = { s: "" };
    stream.setEncoding("utf8");
    stream.on("data", (chunk: string) => {
      buf.s += chunk;
      this.drain(buf);
    });
    stream.on("end", () => {
      if (buf.s !== "") {
        this.line(buf.s);
        buf.s = "";
      }
    });
  }

  // drain hands on every complete line in the buffer; a trailing
  // partial line waits for the next chunk.
  private drain(buf: { s: string }): void {
    for (;;) {
      const i = buf.s.indexOf("\n");
      if (i < 0) {
        return;
      }
      const line = buf.s.slice(0, i);
      buf.s = buf.s.slice(i + 1);
      this.line(line);
    }
  }

  // line is one line of the run's output: kept for a failure message,
  // parsed for records, and the run-shape records turned into state and
  // events.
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
    }
    for (const l of this.listeners) {
      l.onRecords?.([r]);
    }
  }

  dispose(): void {
    void this.stop();
  }
}

// resolvePublishPath answers the launcher to spawn from the setting's
// value: an absolute path as it is, a relative one joined to the
// workspace folder (and checked), a bare name for spawn to find on
// PATH; err says why it cannot be run.
export type ResolvedPath = { path: string; err?: undefined } | { err: string; path?: undefined };

export function resolvePublishPath(workspace: vscode.WorkspaceFolder, value: string): ResolvedPath {
  const bare = !value.includes("/") && !value.includes("\\") && !value.includes(path.sep);
  if (bare) {
    return { path: value }; // spawn resolves it on PATH
  }
  const p = path.isAbsolute(value) ? value : path.join(workspace.uri.fsPath, value);
  if (!fs.existsSync(p)) {
    return { err: `the publish path does not exist: ${p} (sysml-preview.publishPath)` };
  }
  return { path: p };
}

// resolvePort answers a concrete port for -serve: the setting's own
// when it is positive, else one the kernel just found free (a bind on
// port 0; the small window until the server listens is accepted, as
// the plan has it).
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

// killTree ends a run's process tree: the group it leads on POSIX, the
// tree Windows finds by id.
function killTree(pid: number): void {
  try {
    if (process.platform === "win32") {
      cp.exec(`taskkill /PID ${pid} /T /F`);
    } else {
      process.kill(-pid, "SIGTERM");
    }
  } catch {
    // already gone
  }
}

// grace gives a killed tree StopGrace to be gone.
function grace(child: cp.ChildProcess): Promise<void> {
  return new Promise((resolve) => {
    const done = () => resolve();
    child.once("close", done);
    setTimeout(() => {
      if (child.pid) {
        try {
          process.kill(-child.pid, "SIGKILL");
        } catch {
          // already gone
        }
      }
      done();
    }, StopGrace);
  });
}

function message(e: unknown): string {
  return e instanceof Error ? e.message : String(e);
}
