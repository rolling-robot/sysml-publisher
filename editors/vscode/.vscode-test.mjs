import { defineConfig } from "@vscode/test-cli";
import { resolve } from "path";

// The integration tests run against a downloaded stable VS Code, in
// the test-workspace workspace (one small model), over the real stack:
// the extension (this checkout's source, or the packaged .vsix when
// SYSML_PREVIEW_VSIX names one — installed here before the run)
// publishes through an external sysml-grpc the suite starts itself. A
// run without anything to obtain — the tests skip with the reason — is
// visible, not silent (the Servicetest rule).
const args = [resolve("test-workspace")];
if (process.env.SYSML_PREVIEW_VSIX) {
  const { execSync } = await import("node:child_process");
  execSync(
    `${resolve(".vscode-test", "vscode-linux-x64-1.150.0", "bin", "code")} ` +
    `--install-extension "${process.env.SYSML_PREVIEW_VSIX}" --force`,
    { stdio: "inherit" },
  );
  // No --disable-extensions: the instance has only the packaged
  // extension, and it must load.
  process.env.SYSML_PREVIEW_VSIX_INSTALLED = "1";
} else {
  args.push("--disable-extensions");
}
export default defineConfig({
  files: "out/test/extension.test.js",
  launchArgs: args,
  // The spec reporter's output does not survive this host's plumbing
  // here; the JSON reporter writes the run's results to a file the
  // invoker can read.
  mocha: { timeout: 300000, reporter: "json", reporterOptions: { output: "test-results.json" } },
});
