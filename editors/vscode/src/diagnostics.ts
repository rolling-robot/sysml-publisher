// The diagnostics (PLAN.md's Phase 4): the run's log records mapped
// onto the model documents. Model errors are errors, model warnings and
// macro warnings are warnings; each carries the file:line the record
// names, resolved against the workspace the run published.
//
// The run's publish attempts decide what replaces what. A successful
// publish ("site published", "site republished") is a clean verdict on
// the model as it was: the warnings shown come from that publish's own
// records, and the errors of any failed attempt before it are gone. A
// failed republish keeps the published site, so the warnings of the
// last good publish stay on screen; the failed attempt's model errors
// are added — never silently dropped, for the user must see why the
// site stopped following the model. A warning that names no place (a
// macro the Sources machinery could not locate, MC-19) is left off:
// there is no document to put it on.

import * as path from "path";
import * as vscode from "vscode";
import { LogRecord } from "./log";

export class Diagnostics {
  private readonly errors = vscode.languages.createDiagnosticCollection("SysML Preview (errors)");
  private readonly warnings = vscode.languages.createDiagnosticCollection("SysML Preview (warnings)");
  private attempt: LogRecord[] = []; // the model errors of the current attempt
  private clean: LogRecord[] = [];   // the warnings of the last good publish

  onRecords(records: readonly LogRecord[], workspace: vscode.WorkspaceFolder): void {
    for (const r of records) {
      if (r.msg === "model error") {
        this.attempt.push(r);
      } else if (isDiagnosticWorthy(r)) {
        this.clean.push(r);
      } else if (r.msg === "site published" || r.msg === "site republished") {
        // The publish succeeded: its own warnings are the whole truth.
        this.errors.clear();
        this.attempt = [];
        this.warnings.clear();
        const all = this.clean;
        this.clean = [];
        this.apply(all, workspace, this.warnings);
      } else if (r.msg.startsWith("publishing failed") || r.msg.startsWith("republishing failed")) {
        this.finalizeAttempt(workspace);
      }
    }
  }

  // finalizeAttempt puts the current attempt's model errors on screen;
  // the extension calls it when a run exits nonzero, in case its
  // records were not enough (a usage error closes without a
  // "publishing failed" record).
  finalizeAttempt(workspace: vscode.WorkspaceFolder): void {
    const errs = this.attempt;
    this.attempt = [];
    this.apply(errs, workspace, this.errors);
  }

  clear(): void {
    this.errors.clear();
    this.warnings.clear();
    this.attempt = [];
    this.clean = [];
  }

  dispose(): void {
    this.errors.dispose();
    this.warnings.dispose();
  }

  private apply(records: readonly LogRecord[], workspace: vscode.WorkspaceFolder, into: vscode.DiagnosticCollection): void {
    const byFile = new Map<string, vscode.Diagnostic[]>();
    for (const r of records) {
      const d = diagnosticOf(r, workspace);
      if (!d) {
        continue;
      }
      const list = byFile.get(d[0].fsPath) ?? [];
      list.push(d[1]);
      byFile.set(d[0].fsPath, list);
    }
    for (const [file, diags] of byFile) {
      const existing = into.get(vscode.Uri.file(file)) ?? [];
      into.set(vscode.Uri.file(file), existing.concat(diags));
    }
  }
}

// isDiagnosticWorthy is a record that names a place in the model's
// files: a model warning ("model warning", diagnostic=...) or a macro
// warning (msg the message, page, macro and location the fields apart,
// CLI-6).
function isDiagnosticWorthy(r: LogRecord): boolean {
  if (r.msg === "model warning" && typeof r.diagnostic === "string") {
    return true;
  }
  return r.level === "warn" && typeof r.macro === "string" && typeof r.location === "string";
}

// diagnosticOf turns one record into a [uri, diagnostic] pair, or
// undefined when it names no place in the files.
function diagnosticOf(r: LogRecord, workspace: vscode.WorkspaceFolder): [vscode.Uri, vscode.Diagnostic] | undefined {
  if (isMacroWarning(r)) {
    return located(workspace, r.location as string, `${r.macro}: ${r.msg}`, vscode.DiagnosticSeverity.Warning);
  }
  const text = r.diagnostic;
  if (typeof text !== "string") {
    return undefined;
  }
  // The service's diagnostics name file:line:col, then error or
  // warning, then the message (ER-2's shape).
  const m = /^([^:]+):(\d+):(\d+): (?:error|warning): (.*)$/.exec(text);
  if (!m) {
    return undefined;
  }
  const severity = r.msg === "model error"
    ? vscode.DiagnosticSeverity.Error
    : vscode.DiagnosticSeverity.Warning;
  return located(workspace, `${m[1]}:${m[2]}`, m[4], severity);
}

// located answers the diagnostic a "file:line" pair and a message
// name: the file resolved against the workspace (the run names files
// relative to its cwd, or absolutely when -model was), the line
// 0-based for the API.
function located(workspace: vscode.WorkspaceFolder, fileLine: string, message: string, severity: vscode.DiagnosticSeverity): [vscode.Uri, vscode.Diagnostic] | undefined {
  const i = fileLine.lastIndexOf(":");
  if (i < 0) {
    return undefined;
  }
  const file = fileLine.slice(0, i);
  const line = Number(fileLine.slice(i + 1));
  if (!Number.isFinite(line) || line < 1) {
    return undefined;
  }
  const uri = path.isAbsolute(file) ? vscode.Uri.file(file) : vscode.Uri.file(path.resolve(workspace.uri.fsPath, file));
  const d = new vscode.Diagnostic(new vscode.Range(line - 1, 0, line - 1, 200), message, severity);
  d.source = "SysML Preview";
  return [uri, d];
}

function isMacroWarning(r: LogRecord): boolean {
  return r.level === "warn" && typeof r.macro === "string" && typeof r.location === "string";
}
