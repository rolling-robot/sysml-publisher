// SysML Preview: a thin extension around the sysml-publish pipeline —
// the live preview (-serve PORT, CLI-11) is the engine; this extension
// is a launcher, a sync layer and a diagnostics surface (PLAN.md, the
// VS Code extension section). This first phase starts and stops the
// pipeline and shows its state in the status bar; the preview panel
// and the diagnostics follow in the next phases.

import * as vscode from "vscode";
import { PipelineManager, State } from "./pipeline";

export function activate(context: vscode.ExtensionContext): void {
  const manager = new PipelineManager();
  const bar = vscode.window.createStatusBarItem(vscode.StatusBarAlignment.Right, 100);
  bar.name = "SysML Preview";

  const setState = (state: State, detail?: string) => {
    switch (state) {
      case "starting":
        bar.text = "$(sync~spin) SysML";
        bar.tooltip = "Publishing the model…";
        break;
      case "serving":
        bar.text = "$(browser) SysML";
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

  context.subscriptions.push(
    bar,
    manager.on({ onState: setState }),
    manager,
    vscode.commands.registerCommand("sysml-preview.previewSite", async () => {
      const ws = workspaceFolder();
      if (!ws) {
        void vscode.window.showErrorMessage("SysML Preview: open a workspace with the model first");
        return;
      }
      await manager.start(ws);
    }),
    vscode.commands.registerCommand("sysml-preview.stopPreview", () => manager.stop()),
    vscode.commands.registerCommand("sysml-preview.restartPreview", async () => {
      const ws = workspaceFolder();
      if (!ws) {
        void vscode.window.showErrorMessage("SysML Preview: open a workspace with the model first");
        return;
      }
      await manager.restart(ws);
    }),
    // The preview panel (an iframe on the served site, with sync from
    // the active editor over the site manifest, PT-7) is the next
    // phase; until it lands the command says so.
    vscode.commands.registerCommand("sysml-preview.revealCurrentPage", () => {
      void vscode.window.showInformationMessage(
        "SysML Preview: the preview panel arrives with the next phase",
      );
    }),
  );
}

export function deactivate(): Promise<void> {
  return Promise.resolve();
}

// workspaceFolder is the one the commands act on: the active editor's,
// else the first workspace folder.
function workspaceFolder(): vscode.WorkspaceFolder | undefined {
  const uri = vscode.window.activeTextEditor?.document.uri;
  if (uri) {
    const ws = vscode.workspace.getWorkspaceFolder(uri);
    if (ws) {
      return ws;
    }
  }
  return vscode.workspace.workspaceFolders?.[0];
}
