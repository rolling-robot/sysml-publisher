// Bundles the unit tests for plain node (mocha, no VS Code host):
// they cover the modules that need no vscode API at run time — the log
// record parser and the manifest resolver.
import { readdirSync } from "fs";
import * as esbuild from "esbuild";

const files = readdirSync("test/unit")
  .filter((f) => f.endsWith(".test.ts"))
  .map((f) => `test/unit/${f}`);

await esbuild.build({
  entryPoints: files,
  outdir: "out-test/unit",
  bundle: true,
  format: "cjs",
  platform: "node",
  external: ["vscode"],
  sourcemap: false,
  logLevel: "warning",
});
