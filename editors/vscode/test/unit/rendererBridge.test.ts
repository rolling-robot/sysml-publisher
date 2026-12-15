// The renderer bridge (EX-10) over a stub program: the POST /dot and
// /drawio endpoints, the cannot-run and failed-run statuses, and the
// method guard. Plain node — no VS Code host.

import * as assert from "node:assert";
import { chmodSync, mkdtempSync, writeFileSync } from "fs";
import * as os from "os";
import * as path from "path";
import { startRendererBridge } from "../../src/rendererBridge";

// A stub program: whatever a test writes into the script file.
function stub(dir: string, name: string, body: string): string {
  const file = path.join(dir, name);
  writeFileSync(file, body);
  chmodSync(file, 0o755);
  return file;
}

// The stub dot: reads its stdin, answers a fixed SVG.
const DOT_STUB = "#!/bin/sh\nprintf '<svg xmlns=\"http://www.w3.org/2000/svg\"><title>stub dot</title></svg>'\n";

// The stub drawio export: finds its -o argument and writes a fixed SVG
// beside it (the desktop application's write-out, one call).
const DRAWIO_STUB = `#!/bin/sh
out=""
prev=""
for a in "$@"; do
  if [ "$prev" = "-o" ]; then out="$a"; fi
  prev="$a"
done
printf '<svg xmlns="http://www.w3.org/2000/svg"><title>stub drawio</title></svg>' > "$out"
`;

function post(url: string, body: string): Promise<{ status: number; text: string }> {
  return fetch(url, { method: "POST", body }).then((r) =>
    r.text().then((text) => ({ status: r.status, text })),
  );
}

describe("renderer bridge", function () {
  let address = "";
  let close: () => Promise<void> = async () => undefined;
  let dir = "";

  before(async function () {
    dir = mkdtempSync(path.join(os.tmpdir(), "bridge-test-"));
    const bridge = await startRendererBridge(stub(dir, "dot", DOT_STUB), stub(dir, "drawio", DRAWIO_STUB));
    address = bridge.address;
    close = bridge.close;
  });

  after(async function () {
    await close();
  });

  it("answers a dot rendering with the program's SVG", async function () {
    const r = await post(`${address}/dot`, "digraph { a -> b }");
    assert.strictEqual(r.status, 200);
    assert.ok(r.text.includes("<title>stub dot</title>"));
  });

  it("answers a drawio rendering with the export's SVG", async function () {
    const r = await post(`${address}/drawio`, "<mxfile/>");
    assert.strictEqual(r.status, 200);
    assert.ok(r.text.includes("<title>stub drawio</title>"));
  });

  it("answers 503 when the program cannot be started, the CLI's wording", async function () {
    const bridge = await startRendererBridge("/nonexistent/dot", "/nonexistent/drawio");
    try {
      // The message is the CLI's (MC-21, EX-10): the system error's own
      // phrase and the command as given.
      const r = await post(`${bridge.address}/dot`, "digraph {}");
      assert.strictEqual(r.status, 503);
      assert.strictEqual(r.text, "cannot run dot: No such file or directory - /nonexistent/dot");
      // A drawio the machine lacks is no failure for the caller: the
      // status is the same, the rendering falls back to its source.
      const d = await post(`${bridge.address}/drawio`, "<mxfile/>");
      assert.strictEqual(d.status, 503);
      assert.strictEqual(d.text, "cannot run drawio: No such file or directory - /nonexistent/drawio");
    } finally {
      await bridge.close();
    }
  });

  it("answers 500 when the program fails, its last stderr line the reason", async function () {
    const angry = stub(dir, "angry", "#!/bin/sh\necho 'boom first' >&2\necho 'boom last' >&2\nexit 3\n");
    const bridge = await startRendererBridge(angry, angry);
    try {
      // The label is the endpoint's, as the CLI's is (the program may
      // be any path): "dot:", never the stub's own name. Every stderr
      // line is kept, joined with "; " — the CLI's stderr_reason.
      const r = await post(`${bridge.address}/dot`, "digraph {}");
      assert.strictEqual(r.status, 500);
      assert.strictEqual(r.text, "dot: boom first; boom last");
    } finally {
      await bridge.close();
    }
  });

  it("names a layout engine's own error, the program's name-prefix stripped", async function () {
    // A program that prefixes its stderr with its own path: the CLI's
    // last_line strips the command-as-given prefix, the bridge strips
    // the same, so both tools warn with one message.
    const neato = stub(dir, "neato", "#!/bin/sh\necho \"$0: Error: Layout type: \\\"neato\\\" not recognized\" >&2\nexit 1\n");
    const bridge = await startRendererBridge(neato, neato);
    try {
      const r = await post(`${bridge.address}/dot`, "digraph {}");
      assert.strictEqual(r.status, 500);
      assert.strictEqual(r.text, 'dot: Error: Layout type: "neato" not recognized');
    } finally {
      await bridge.close();
    }
  });

  it("answers 405 to a GET", async function () {
    const r = await fetch(`${address}/dot`).then((x) => x.status);
    assert.strictEqual(r, 405);
  });
});
