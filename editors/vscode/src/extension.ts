// SysML Preview: a thin extension around the sysml-publish pipeline —
// the live preview (-serve PORT, CLI-11) is the engine; this extension
// is a launcher, a sync layer and a diagnostics surface (PLAN.md, the
// VS Code extension section). Preview Site starts the publish loop and
// opens the panel on it; the panel follows the active editor through
// the site manifest (PT-7, page-level sync); the model's errors and
// warnings land in the Problems panel.

import * as path from "path";
import * as vscode from "vscode";
import { Diagnostics } from "./diagnostics";
import { loadManifest, resolvePage, siteDirFor } from "./manifest";
import { PreviewPanel } from "./panel";
import { PipelineManager, State } from "./pipeline";

export function activate(context: vscode.ExtensionContext): void {
  const manager = new PipelineManager(context.extensionPath);
  const panel = new PreviewPanel();
  const diagnostics = new Diagnostics();
  let baseUrl: string | undefined;

  // workspace is the one the commands act on: the active editor's,
  // else the first workspace folder.
  const workspace = (): vscode.WorkspaceFolder | undefined => {
    const uri = vscode.window.activeTextEditor?.document.uri;
    const ws = uri && vscode.workspace.getWorkspaceFolder(uri);
    return ws ?? vscode.workspace.workspaceFolders?.[0];
  };

  // sync points the panel at the active editor's page, when the
  // preview serves: the manifest (PT-7) resolves the document, and the
  // caret line picks among the elements one file documents. It answers
  // whether it pointed the panel — false when nothing resolved, so a
  // caller that must show the site as it now is can fall back to
  // reloading the page the panel shows.
  const sync = (refresh = false): boolean => {
    if (!baseUrl || !manager.url) {
      return false;
    }
    const ws = workspace();
    if (!ws) {
      return false;
    }
    const editor = vscode.window.activeTextEditor;
    if (!editor || !isModelDocument(editor.document.uri)) {
      return false;
    }
    const m = loadManifest(path.join(ws.uri.fsPath, siteDirFor(ws)));
    if (!m) {
      return false;
    }
    const page = resolvePage(m, editor.document.uri.fsPath, editor.selection.active.line + 1);
    if (!page) {
      return false; // this document shows no page; the panel keeps its own
    }
    if (refresh) {
      panel.reload(manager.url, page.href);
    } else {
      panel.navigate(manager.url, page.href);
    }
    return true;
  };

  const setState = (state: State, detail?: string) => {
    switch (state) {
      case "starting":
        bar.text = "$(sync~spin) SysML";
        bar.tooltip = "Publishing the model…";
        break;
      case "serving":
        bar.text = "$(browser) SysML";
        baseUrl = detail;
        if (!panel.open) {
          panel.show(manager.url ?? detail!);
          sync();
        }
        bar.tooltip = detail ? `Preview serving ${detail}` : "Preview serving";
        break;
      case "failed":
        bar.text = "$(error) SysML";
        bar.tooltip = detail ?? "The preview failed";
        break;
      default:
        bar.hide();
        return;
    }
    bar.show();
  };

  const bar = vscode.window.createStatusBarItem(vscode.StatusBarAlignment.Right, 100);
  bar.name = "SysML Preview";

  context.subscriptions.push(
    bar,
    manager,
    diagnostics,
    manager.on({
      onState: setState,
      onPublished: () => {
        // The published site changed (the success records were already
        // turned into diagnostics): the panel shows the site as it now
        // is (EX-2). When the active editor is a model document that
        // resolves, the refresh is its page; when nothing resolves —
        // the preview itself in focus, or a document no page shows —
        // the panel reloads the page it shows, so a republish is never
        // left on display stale.
        if (!sync(true) && manager.url) {
          panel.reloadCurrent(manager.url);
        }
      },
      onRecords: (records) => {
        const ws = workspace();
        if (ws) {
          diagnostics.onRecords(records, ws);
        }
      },
    }),
    // A stop is a user act: the diagnostics of a run that is gone are
    // stale, and the panel closes with it. A failure keeps the panel:
    // the site it shows stays on disk.
    manager.on({
      onState: (state) => {
        if (state === "stopped") {
          diagnostics.clear();
          panel.close();
          baseUrl = undefined;
        }
      },
    }),
    // Sync follows the active editor and its caret (page-level: a
    // file that documents several elements changes page as the caret
    // moves among them).
    vscode.window.onDidChangeActiveTextEditor(() => sync()),
    vscode.window.onDidChangeTextEditorSelection((e) => {
      if (e.textEditor === vscode.window.activeTextEditor) {
        sync();
      }
    }),
    vscode.commands.registerCommand("sysml-preview.previewSite", async () => {
      const ws = workspace();
      if (!ws) {
        void vscode.window.showErrorMessage("SysML Preview: open a workspace with the model first");
        return;
      }
      await manager.start(ws);
    }),
    vscode.commands.registerCommand("sysml-preview.stopPreview", () => manager.stop()),
    vscode.commands.registerCommand("sysml-preview.restartPreview", async () => {
      const ws = workspace();
      if (!ws) {
        void vscode.window.showErrorMessage("SysML Preview: open a workspace with the model first");
        return;
      }
      await manager.restart(ws);
    }),
    // Reveal: the page of the active editor's document, started
    // preview or not; without a match it says so.
    vscode.commands.registerCommand("sysml-preview.revealCurrentPage", async () => {
      const ws = workspace();
      const doc = vscode.window.activeTextEditor?.document;
      if (!ws || !doc || !isModelDocument(doc.uri)) {
        void vscode.window.showInformationMessage(
          "SysML Preview: the active editor is not a SysML model document",
        );
        return;
      }
      if (!manager.url) {
        await manager.start(ws);
        return; // serving shows the panel and syncs
      }
      const m = loadManifest(path.join(ws.uri.fsPath, siteDirFor(ws)));
      const page = m && resolvePage(m, doc.uri.fsPath);
      if (!page) {
        void vscode.window.showInformationMessage(
          `SysML Preview: no page of the published site shows ${path.basename(doc.uri.fsPath)}`,
        );
        return;
      }
      panel.show(manager.url);
      panel.navigate(manager.url, page.href);
    }),
  );
}

export function deactivate(): Promise<void> {
  return Promise.resolve();
}

// isModelDocument is whether a URI is one of the model's documents,
// which the sync and the Reveal command act on: .sysml and .kerml.
function isModelDocument(uri: vscode.Uri): boolean {
  const ext = path.extname(uri.fsPath).toLowerCase();
  return ext === ".sysml" || ext === ".kerml";
}
