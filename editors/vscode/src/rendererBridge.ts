// The renderer bridge (EX-10): the loopback HTTP server that runs the
// two program renders the WASM engine cannot — Graphviz's dot for a
// diagram, draw.io's export for a drawio rendering. The engine's views
// renderer POSTs the source and reads the SVG back, the way the
// command line's Views::InProcess shells out; the programs are named by
// the settings (the CLI's -dot and -drawio). This side is plain
// node:http and child_process, like the service preflight — never the
// host's fetch.

import { spawn } from "child_process";
import * as fs from "fs";
import * as http from "http";
import * as os from "os";
import * as path from "path";

export interface RendererBridge {
  // The address the Ruby client posts to, http://127.0.0.1:PORT.
  address: string;
  close(): Promise<void>;
}

// startRendererBridge listens on 127.0.0.1 with a port the kernel
// picks, like the sysml-grpc's own -port 0. dot and drawio name the
// programs: a path or a name looked up on PATH.
export function startRendererBridge(dot: string, drawio: string): Promise<RendererBridge> {
  return new Promise((resolve, reject) => {
    const server = http.createServer((req, res) => {
      answer(req, res, dot, drawio);
    });
    server.once("error", reject);
    server.listen(0, "127.0.0.1", () => {
      const port = (server.address() as { port: number }).port;
      resolve({
        address: `http://127.0.0.1:${port}`,
        close: () => new Promise((done) => server.close(() => done())),
      });
    });
  });
}

function answer(req: http.IncomingMessage, res: http.ServerResponse, dot: string, drawio: string): void {
  if (req.method !== "POST") {
    res.writeHead(405).end();
    return;
  }
  const chunks: Buffer[] = [];
  req.on("data", (c: Buffer) => chunks.push(c));
  req.on("end", () => {
    const src = Buffer.concat(chunks).toString("utf8");
    if (req.url === "/dot") {
      // The diagram: dot -Tsvg, the rendering on stdin, the SVG on
      // stdout (the CLI's layout, Open3.capture3's shape).
      runProgram(dot, ["-Tsvg"], src)
        .then((svg) => ok(res, svg))
        .catch((e: RenderError) => fail(res, e));
    } else if (req.url === "/drawio") {
      // The drawio rendering: the source to a temporary .drawio,
      // `-x -f svg` into a temporary .svg, the SVG read back and both
      // files deleted (the CLI's export_drawio, one temp folder).
      exportDrawio(drawio, src)
        .then((svg) => (svg ? ok(res, svg) : fail(res, { kind: "failed", message: "the export wrote nothing" })))
        .catch((e: RenderError) => fail(res, e));
    } else {
      res.writeHead(404).end();
    }
  });
}

function ok(res: http.ServerResponse, svg: string): void {
  res.writeHead(200, { "content-type": "image/svg+xml" });
  res.end(svg);
}

// fail carries the reason as the body's text: cannot-run is 503 (the
// machine lacks the program), a failed run 500 (its last stderr line).
// A cannot-run drawio is no failure for the caller — the rendering
// falls back to its source (MC-21) — the status makes both readable.
function fail(res: http.ServerResponse, e: RenderError): void {
  res.writeHead(e.kind === "cannot-run" ? 503 : 500, { "content-type": "text/plain; charset=utf-8" });
  res.end(e.message);
}

interface RenderError {
  kind: "cannot-run" | "failed";
  message: string;
}

// runProgram runs the program with the source on stdin and answers its
// stdout. A program that cannot be started is 503's cannot-run; one
// that fails is 500's failed-run, its last stderr line the reason (the
// CLI's last_line rule).
function runProgram(program: string, argv: string[], stdin = ""): Promise<string> {
  return new Promise((resolve, reject) => {
    // A spawn that throws is invalid arguments; a missing program is an
    // error event, handled below.
    const child = spawn(program, argv);
    let out = "";
    let err = "";
    child.stdout.on("data", (c: Buffer) => (out += c.toString("utf8")));
    child.stderr.on("data", (c: Buffer) => (err += c.toString("utf8")));
    child.on("error", (e: Error & { code?: string }) => {
      reject({ kind: "cannot-run", message: `cannot run ${path.basename(program)}: ${e.message}` });
    });
    child.on("close", (code: number | null) => {
      if (code === 0) {
        resolve(out);
        return;
      }
      const last = err.trim().split("\n").pop() ?? "";
      reject({
        kind: "failed",
        message: `${path.basename(program)}: ${last || `exit status ${code}`}`,
      });
    });
    child.stdin.on("error", () => { /* the close carries the failure */ });
    child.stdin.end(stdin);
  });
}

// exportDrawio draws a draw.io rendering as SVG the way the desktop
// application writes a file out: the rendering to a temporary .drawio,
// `-x -f svg -o out src`, the SVG read back and both files deleted.
function exportDrawio(program: string, xml: string): Promise<string | null> {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), "sysml-preview-drawio-"));
  const src = path.join(dir, "rendering.drawio");
  const out = path.join(dir, "rendering.svg");
  fs.writeFileSync(src, xml);
  return runProgram(program, ["-x", "-f", "svg", "-o", out, src])
    .then(() => {
      const svg = fs.readFileSync(out, "utf8");
      return svg.length ? svg : null;
    })
    .finally(() => fs.rmSync(dir, { recursive: true, force: true }));
}
