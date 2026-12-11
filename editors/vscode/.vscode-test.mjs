import { defineConfig } from "@vscode/test-cli";
import { resolve } from "path";

// The integration tests run against a downloaded stable VS Code, in
// the test-workspace workspace (one small model), over the real stack:
// the extension spawns the repo's launcher, which starts its own
// sysml-grpc (-api local). A run without anything to obtain — the
// tests skip with the reason — is visible, not silent (the
// Servicetest rule).
export default defineConfig({
  files: "out/test/extension.test.js",
  launchArgs: [resolve("test-workspace"), "--disable-extensions"],
  // The spec reporter's output does not survive this host's plumbing
  // here; the JSON reporter writes the run's results to a file the
  // invoker can read.
  mocha: { timeout: 300000, reporter: "json", reporterOptions: { output: "test-results.json" } },
});
