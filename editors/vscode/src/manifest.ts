// The site manifest (PT-7) and the page it names for a document: the
// sync layer reads site.json after every site published record — it
// never caches across publishes — and answers the page the active
// editor's document, and its caret line, is documented on.

import * as fs from "fs";
import * as path from "path";
import * as vscode from "vscode";

export interface ManifestPage {
  element: string;
  name: string;
  href: string;
  file?: string;
  line?: number;
}

export interface Manifest {
  generatedAt: string;
  landing: string;
  pages: ManifestPage[];
}

// SiteDirDefault is the site folder when the config file names none
// (CLI-3).
const SiteDirDefault = "site";

// siteDir is the workspace's site folder: the config file's [site] dir
// when the workspace has a sysml-publish.toml that sets one, else the
// default. The subset the tool allows is small: sections, keys and
// string values.
export function siteDirFor(workspace: vscode.WorkspaceFolder): string {
  try {
    const text = fs.readFileSync(path.join(workspace.uri.fsPath, "sysml-publish.toml"), "utf8");
    return siteDirFromToml(text) ?? SiteDirDefault;
  } catch {
    return SiteDirDefault;
  }
}

// siteDirFromToml answers the [site] dir value of a config file's
// text, or undefined when it sets none. Comments, blank lines and
// other sections are skipped; the last [site] dir wins, as the tool's
// own reader is strict about duplicates (CFG-7's strictness is the
// tool's; here the last wins is enough for a preview).
export function siteDirFromToml(text: string): string | undefined {
  let dir: string | undefined;
  let section = "";
  for (const raw of text.split("\n")) {
    const line = raw.replace(/#.*$/, "").trim();
    if (line === "") {
      continue;
    }
    if (line.startsWith("[") && line.endsWith("]")) {
      section = line.slice(1, -1).trim();
      continue;
    }
    const eq = line.indexOf("=");
    if (eq < 0 || section !== "site") {
      continue;
    }
    if (line.slice(0, eq).trim() === "dir") {
      dir = tomlValue(line.slice(eq + 1).trim());
    }
  }
  return dir;
}

function tomlValue(s: string): string | undefined {
  if (s.startsWith('"') && s.endsWith('"') && s.length >= 2) {
    return s.slice(1, -1);
  }
  if (s.startsWith("'") && s.endsWith("'") && s.length >= 2) {
    return s.slice(1, -1);
  }
  return s === "" ? undefined : s;
}

// loadManifest reads the site folder's manifest, or answers undefined
// when there is none yet (no publish ran, or it failed: a failing run
// writes nothing).
export function loadManifest(siteDir: string): Manifest | undefined {
  let text: string;
  try {
    text = fs.readFileSync(path.join(siteDir, "site.json"), "utf8");
  } catch {
    return undefined;
  }
  try {
    const m: unknown = JSON.parse(text);
    if (isManifest(m)) {
      return m;
    }
  } catch {
    // a half-written manifest is not one
  }
  return undefined;
}

function isManifest(m: unknown): m is Manifest {
  if (typeof m !== "object" || m === null) {
    return false;
  }
  const r = m as Record<string, unknown>;
  return typeof r.generatedAt === "string" &&
    typeof r.landing === "string" &&
    Array.isArray(r.pages);
}

// resolvePage answers the manifest page the document, and the caret
// line, is documented on: the page whose representation starts at or
// before the caret in the same file, nearest one first — a file that
// documents several elements shows a different page as the caret moves
// (page-level sync, v1). No line: the file's first documented element.
// undefined: nothing in the manifest locates this document.
export function resolvePage(m: Manifest, file: string, line?: number): ManifestPage | undefined {
  const want = path.resolve(file);
  const same = m.pages.filter((p) => p.file !== undefined && path.resolve(p.file) === want);
  if (same.length === 0) {
    return undefined;
  }
  if (line === undefined) {
    return same[0];
  }
  // A page's entry carries its first representation's location, and
  // representations an owner documents are located once on every page
  // that shows them (PG-7): several entries can share a file and line,
  // and the tree's first one wins, so the resolution is deterministic.
  let best: ManifestPage | undefined;
  for (const p of same) {
    const l = p.line ?? 0;
    if (l <= line && (best === undefined || l > (best.line ?? 0))) {
      best = p;
    }
  }
  return best ?? same[0];
}
