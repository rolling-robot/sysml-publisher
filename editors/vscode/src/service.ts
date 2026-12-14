// The SysML service the extension starts (EX-5): the sysml-grpc binary
// the sysmlGrpcPath setting names (a path, or a name looked up on
// PATH), run with kernel-chosen ports — `-port 0 -report-address
// -health-port 0` — whose first stdout line is the address to dial.
// The shape is the command line's `-api local` (Service.serve in the
// Ruby side): a stopped service is stopped hard (TERM, then KILL), and
// its log is kept draining so it never blocks writing it.
//
// The process tree is the extension host's: VS Code kills it when the
// host exits; the explicit stop below is the reliable shutdown while
// the host lives.

import { spawn, execFile, ChildProcess } from "child_process";
import * as fs from "fs";
import * as path from "path";

export interface SysmlService {
  // address is the host:port the service reported on stdout.
  readonly address: string;
  // binary is the resolved path the service was started from, for
  // messages.
  readonly binary: string;
  // logTail is the service's stderr so far, one line — what the
  // service last said. A service that dies after a successful start
  // explains itself through it: the preflight that finds the address
  // unanswered attaches it to the failure record (EX-8).
  logTail(): string;
  stop(): Promise<void>;
}

// live is the service processes running in this host, and the exit
// hook the first registration installs: when the extension host exits
// by an orderly path dispose did not reach, the hook kills them — on
// Linux a child the host leaves behind survives its death. A host
// killed hard (SIGKILL) orphans the service still; that residual risk
// stays.
const live = new Set<ChildProcess>();
let exitHookInstalled = false;
function registerExitHook(child: ChildProcess): void {
  live.add(child);
  child.once("exit", () => live.delete(child));
  if (!exitHookInstalled) {
    exitHookInstalled = true;
    process.once("exit", () => {
      for (const c of live) {
        try {
          c.kill("SIGKILL");
        } catch {
          // already gone
        }
      }
      live.clear();
    });
  }
}

// startService resolves the setting's value and starts the service
// from it. A name without a directory separator is looked up on PATH
// (the CLI's own rule); anything not found, or that prints no address,
// fails with the service's stderr beside the message.
export async function startService(setting: string): Promise<SysmlService> {
  const binary = await resolveBinary(setting);
  const child = spawn(binary, ["-port", "0", "-report-address", "-health-port", "0"], {
    stdio: ["ignore", "pipe", "pipe"],
  });
  registerExitHook(child);
  const stderrChunks: Buffer[] = [];
  child.stderr.on("data", (d: Buffer) => {
    stderrChunks.push(d);
    if (stderrChunks.length > 100) {
      stderrChunks.shift();
    }
  });
  const address = await firstLine(child, () => stderrTail(stderrChunks));
  const tail = (): string => stderrTail(stderrChunks);
  return {
    address,
    binary,
    logTail: tail,
    stop: () => stopProcess(child),
  };
}

// stderrTail is the stderr kept so far, one line — for a failure
// message only; the service's log is not the extension's to report.
function stderrTail(chunks: Buffer[]): string {
  const s = Buffer.concat(chunks.slice(-8)).toString();
  const tail = s.length > 2000 ? s.slice(-2000) : s;
  return tail.split("\n").join(" ").trim();
}

// firstLine waits for the service's report line. A binary that exits,
// or that prints nothing within a minute, is reported with its stderr.
function firstLine(child: ChildProcess, stderr: () => string): Promise<string> {
  return new Promise((resolve, reject) => {
    let acc = "";
    const timer = setTimeout(() => {
      cleanup();
      reject(new Error("sysml-grpc printed no address within 60s"));
    }, 60_000);
    const onStdout = (d: Buffer): void => {
      acc += d.toString();
      const i = acc.indexOf("\n");
      if (i < 0) {
        return;
      }
      const line = acc.slice(0, i).trim();
      cleanup();
      if (line === "") {
        reject(new Error("sysml-grpc printed no address"));
        return;
      }
      resolve(line);
    };
    const onExit = (): void => {
      cleanup();
      const stderrLine = stderr();
      reject(
        new Error(`sysml-grpc exited before reporting an address${stderrLine ? `: ${stderrLine}` : ""}`),
      );
    };
    const cleanup = (): void => {
      clearTimeout(timer);
      child.stdout?.off("data", onStdout);
      child.off("exit", onExit);
    };
    child.stdout?.on("data", onStdout);
    child.on("exit", onExit);
  });
}

// stopProcess stops the service the way Service.serve's stop lambda
// does: TERM, and KILL when it will not go within five seconds.
function stopProcess(child: ChildProcess): Promise<void> {
  return new Promise((resolve) => {
    if (child.exitCode !== null || child.signalCode !== null) {
      resolve();
      return;
    }
    const done = (): void => {
      clearTimeout(timer);
      child.off("exit", done);
      resolve();
    };
    const timer = setTimeout(() => {
      child.off("exit", done);
      try {
        child.kill("SIGKILL");
      } catch {
        // already gone
      }
      resolve();
    }, 5_000);
    child.once("exit", done);
    try {
      child.kill("SIGTERM");
    } catch {
      done();
    }
  });
}

// resolveBinary answers the path to run: an absolute or relative path
// with a directory separator is used as is (and must be executable); a
// bare name is looked up on PATH, like the CLI's service_binary does.
async function resolveBinary(setting: string): Promise<string> {
  const name = setting.trim();
  if (name === "") {
    throw new Error("no sysml-grpc: set sysml-preview.sysmlGrpcPath to the binary's path or its name on PATH");
  }
  if (name.includes(path.sep) || path.isAbsolute(name)) {
    const p = path.resolve(name);
    try {
      fs.accessSync(p, fs.constants.X_OK);
    } catch {
      throw new Error(`no sysml-grpc at ${p}: set sysml-preview.sysmlGrpcPath to the binary's path`);
    }
    return p;
  }
  return new Promise((resolve, reject) => {
    execFile("which", [name], (err, stdout) => {
      if (err || !stdout.trim()) {
        reject(
          new Error(
            `no sysml-grpc named ${name} on PATH: set sysml-preview.sysmlGrpcPath to the binary's path`,
          ),
        );
        return;
      }
      resolve(stdout.trim());
    });
  });
}
