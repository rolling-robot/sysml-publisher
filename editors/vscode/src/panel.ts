// The preview panel (PLAN.md's Phase 3): a webview whose content is an
// iframe on the local preview server (CLI-11), the way the Live
// Preview extension shows its server. The site's relative links, its
// scripts (sorting, the sidebar) and Mermaid work inside the iframe as
// on any server; the panel keeps its context when hidden, so the
// sidebar state and the scroll position survive a switch to the
// editor. Sync (page-level, v1) is navigation: the extension resolves
// the active editor's document through the site manifest (PT-7) and
// points the iframe at that page's URL.

import * as vscode from "vscode";

export class PreviewPanel {
  private panel?: vscode.WebviewPanel;
  private baseUrl?: string;
  private currentHref = "";

  // show opens (or reveals) the panel on a base URL, at the landing
  // page unless a navigation follows.
  show(baseUrl: string): void {
    this.baseUrl = baseUrl;
    if (this.panel) {
      this.panel.reveal();
      return;
    }
    const panel = vscode.window.createWebviewPanel(
      "sysmlPreview",
      "SysML Preview",
      { viewColumn: vscode.ViewColumn.Beside, preserveFocus: true },
      { enableScripts: true, retainContextWhenHidden: true, enableFindWidget: true },
    );
    panel.onDidDispose(() => {
      if (this.panel === panel) {
        this.panel = undefined;
      }
    });
    this.panel = panel;
    this.render(panel, landingUrl(baseUrl));
  }

  // navigate points the iframe at a page of the site (href from the
  // manifest, site-root relative; "" or undefined is the landing
  // page). It does nothing when the panel already shows that page.
  navigate(baseUrl: string, href?: string): void {
    const target = href ?? "";
    if (!this.panel || (target === this.currentHref && baseUrl === this.baseUrl)) {
      return;
    }
    this.baseUrl = baseUrl;
    this.currentHref = target;
    this.load(target);
  }

  // reload re-renders the page the panel shows — after a republish,
  // whose site the iframe would otherwise keep showing from cache; a
  // src set to the URL it already has does not reload it.
  reload(baseUrl: string, href?: string): void {
    if (!this.panel) {
      return;
    }
    this.baseUrl = baseUrl;
    this.currentHref = href ?? "";
    this.load(this.currentHref);
  }

  // reloadCurrent re-renders the page the panel shows — the landing
  // page before any navigation — on the base URL now serving. It is
  // the republish's refresh (EX-2: after every site published or site
  // republished record the panel shows the site as it now is), taken
  // when no model editor resolves to carry the reload: the panel is
  // never left showing the site as it was.
  reloadCurrent(baseUrl: string): void {
    if (!this.panel) {
      return;
    }
    this.baseUrl = baseUrl;
    this.load(this.currentHref);
  }

  close(): void {
    this.panel?.dispose();
    this.panel = undefined;
  }

  get open(): boolean {
    return this.panel !== undefined;
  }

  private load(href: string): void {
    if (!this.panel || !this.baseUrl) {
      return;
    }
    const src = (href === "" ? landingUrl(this.baseUrl) : new URL(href, this.baseUrl).toString()) +
      `?sysml-preview=${Date.now()}`;
    this.render(this.panel, src);
  }

  private render(panel: vscode.WebviewPanel, src: string): void {
    panel.webview.html = `<!DOCTYPE html>
<html>
<head><meta charset="utf-8">
<style>html, body { margin: 0; padding: 0; height: 100%; overflow: hidden; }
iframe { width: 100%; height: 100%; border: 0; display: block; }</style>
</head>
<body><iframe src="${escapeAttr(src)}"></iframe></body>
</html>`;
  }
}

// landingUrl is the site's root: the landing page (PT-5).
function landingUrl(baseUrl: string): string {
  return baseUrl.endsWith("/") ? baseUrl : `${baseUrl}/`;
}

// escapeAttr escapes a value for a double-quoted attribute.
function escapeAttr(s: string): string {
  return s.replace(/&/g, "&amp;").replace(/"/g, "&quot;").replace(/</g, "&lt;");
}
