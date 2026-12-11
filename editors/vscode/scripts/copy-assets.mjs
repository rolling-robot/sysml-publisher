// copy-assets.mjs — the Ruby side of the extension, assembled beside
// the built JavaScript: the WASM module (the npm package's own,
// matched ABI, js gem included), the pure-Ruby gems the pipeline needs
// (asciidoctor, connectrpc), and the tool's lib — everything the
// driver requires without the generated gRPC stubs (no native code,
// DS-5). Development copies from the repo's own paths; the packaged
// .vsix carries the result (the .vscodeignore keeps only ruby/ in).
import { cpSync, existsSync, mkdirSync, readdirSync, rmSync, statSync } from "fs";
import path from "path";
import { fileURLToPath } from "url";

const here = path.dirname(fileURLToPath(import.meta.url)); // editors/vscode/scripts
const ext = path.dirname(here);                            // editors/vscode
const repo = path.resolve(ext, "..", "..");

const wasmSource = path.join(ext, "node_modules", "@ruby", "3.4-wasm-wasi", "dist", "ruby+stdlib.wasm");
const gemOf = (name) => {
  const dir = path.join(repo, "vendor", "bundle", "ruby", "3.4.0", "gems");
  const hit = existsSync(dir)
    ? readdirSync(dir).find((d) => d.startsWith(`${name}-`))
    : undefined;
  if (!hit) {
    throw new Error(`the ${name} gem is not in vendor/bundle; run bundle install in ${repo}`);
  }
  return path.join(dir, hit, "lib");
};

const rubyDir = path.join(ext, "ruby");
// The driver (pipeline.rb) is source, kept; only the copies refresh.
for (const part of ["ruby+stdlib.wasm", "gems", "lib"]) {
  rmSync(path.join(rubyDir, part), { recursive: true, force: true });
}
mkdirSync(rubyDir, { recursive: true });

const copy = (from, to) => {
  if (!existsSync(from)) {
    throw new Error(`missing: ${from}`);
  }
  cpSync(from, to, { recursive: true });
};

copy(wasmSource, path.join(rubyDir, "ruby+stdlib.wasm"));
copy(gemOf("asciidoctor"), path.join(rubyDir, "gems", "asciidoctor", "lib"));
copy(gemOf("connectrpc"), path.join(rubyDir, "gems", "connectrpc", "lib"));
copy(path.join(repo, "lib", "sysml_publisher"), path.join(rubyDir, "lib", "sysml_publisher"));

const mb = (p) => (statSync(p).size / 1048576).toFixed(1);
console.log(`ruby assets: ruby+stdlib.wasm ${mb(path.join(rubyDir, "ruby+stdlib.wasm"))} MB + gems + lib`);
