// The WASM Ruby runtime (EX-5): the extension boots ruby+stdlib.wasm in
// its own host (Node 26), preopens the workspace folder at /workspace,
// and runs the Ruby driver's publish loop. Every publish is one
// evalAsync call on a VM that lives across publishes.
//
// Records reach the manager through a records file: Node's WASI takes
// fd numbers as stdout, so the driver's stdout (one NDJSON record per
// line, CLI-6) goes to a file the manager tails — the same read-fresh
// rule the site manifest follows (PT-7). An overlay that decoded writes
// in memory was tried first (consolePrinter) and cannot work: Ruby
// writes to its stdio during boot, before the overlay can learn the
// instance's memory, and the extension host dies on the first write.

import { closeSync, openSync, readFileSync, readSync, statSync, writeFileSync } from "fs";
import * as os from "os";
import * as path from "path";
import { RubyVM } from "@ruby/wasm-wasi";
import { WASI } from "wasi";

export interface EngineSettings {
  workspace: string;   // the workspace folder on disk
  api: string;         // the sysml-grpc address to publish through
  modelDir: string;    // the model folder, workspace-relative ("model")
  siteDir: string;     // the site folder, workspace-relative ("site")
  title: string;       // the site's title (CFG-4; "" is the site default)
  baseUrl: string;     // the canonical-link base (CFG-5; "" leaves them off)
  url: string;         // the address the preview serves (for `preview served`)
  macrosDir: string;   // the plugins directory, workspace-relative ("macros")
  verbose: boolean;    // the engine's DEBUG records (CLI-6's -v)
  bridge: string;      // the renderer bridge's address (EX-10; "" renders none)
}

export interface RubyRuntime {
  // publish runs one publish; the driver answers whether it succeeded.
  publish(n: number): Promise<boolean>;
  // pump hands the records written since the last pump to onChunk and
  // answers nothing; the manager polls it with the watcher.
  pump(onChunk: (text: string) => void): void;
  dispose(): void;
}

// startRuby boots the VM and loads the driver; it answers a runtime
// whose publish calls one evalAsync each.
export async function startRuby(extensionPath: string, settings: EngineSettings): Promise<RubyRuntime> {
  const bytes = readFileSync(path.join(extensionPath, "ruby", "ruby+stdlib.wasm"));
  const module = await WebAssembly.compile(bytes);

  const recordsPath = path.join(os.tmpdir(), `sysml-preview-records-${process.pid}-${Date.now()}.jsonl`);
  writeFileSync(recordsPath, "");
  const writeFd = openSync(recordsPath, "w");
  const readFd = openSync(recordsPath, "r");
  let readAt = 0;

  const wasi = new WASI({
    version: "preview1",
    returnOnExit: true,
    preopens: {
      "/workspace": settings.workspace,
      "/app": path.join(extensionPath, "ruby"), // the driver's lib and gems
    },
    stdout: writeFd,
    stderr: writeFd,
    env: {
      SYSML_API: settings.api,
      SYSML_MODEL_DIR: settings.modelDir,
      SYSML_SITE_DIR: settings.siteDir,
      SYSML_TITLE: settings.title,
      SYSML_BASE_URL: settings.baseUrl,
      SYSML_PREVIEW_URL: settings.url,
      SYSML_MACROS_DIR: settings.macrosDir,
      SYSML_VERBOSE: settings.verbose ? "1" : "",
      SYSML_RENDER_BRIDGE: settings.bridge,
    },
  });
  const { vm } = await RubyVM.instantiateModule({ module, wasip1: wasi });

  const driver = readFileSync(path.join(extensionPath, "ruby", "pipeline.rb"), "utf8");
  await vm.evalAsync(driver);

  return {
    async publish(n: number): Promise<boolean> {
      const result = await vm.evalAsync(`SysmlPreview.publish(${n})`);
      return result.toString() === "true";
    },
    pump(onChunk: (text: string) => void): void {
      try {
        const size = statSync(recordsPath).size;
        if (size <= readAt) {
          return;
        }
        const buf = Buffer.alloc(size - readAt);
        const n = readSync(readFd, buf, 0, buf.length, readAt);
        readAt += n;
        if (n > 0) {
          onChunk(buf.subarray(0, n).toString("utf8"));
        }
      } catch {
        // a torn write is read whole on the next pump
      }
    },
    dispose(): void {
      try {
        closeSync(writeFd);
      } catch {
        // already closed
      }
      try {
        closeSync(readFd);
      } catch {
        // already closed
      }
      // The records file is left to the OS's tmpdir hygiene.
    },
  };
}
