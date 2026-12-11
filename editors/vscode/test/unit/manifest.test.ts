// The manifest resolver (src/manifest.ts) in plain node: the site
// manifest (PT-7, the sync side EX-2 reads) and the page it names for
// a document — the sync layer's rules, checked against a manifest the
// way the tool writes them (the site_test fixture's shape).
import * as assert from "node:assert";
import * as fs from "fs";
import * as os from "os";
import * as path from "path";
import { loadManifest, resolvePage, siteDirFromToml } from "../../src/manifest";

const MANIFEST = {
  generatedAt: "2026-12-11T07:02:52Z",
  landing: "index.html",
  pages: [
    { element: "S", name: "S", href: "S/index.html" },
    { element: "S::Wheel", name: "Wheel", href: "S/Wheel/index.html", file: "model/wheels.sysml", line: 6 },
    { element: "S::Bike", name: "Bike", href: "S/Bike/index.html", file: "model/wheels.sysml", line: 14 },
    // A usage of Wheel: its page shows Wheel's representation (PG-7),
    // so it shares Wheel's entry's file and line.
    { element: "S::front", name: "front", href: "S/Bike/front/index.html", file: "model/wheels.sysml", line: 6 },
    { element: "S::Other", name: "Other", href: "S/Other/index.html", file: "model/other.sysml", line: 3 },
  ],
};

describe("siteDirFromToml", () => {
  it("answers the [site] dir value", () => {
    assert.equal(siteDirFromToml('[source]\ndir = "model"\n[site]\ndir = "site-out"\n'), "site-out");
  });

  it("skips other sections, comments and blanks", () => {
    assert.equal(
      siteDirFromToml('# doc\n[site]\ntitle = "UAV"\n# dir = "commented"\n\n[macros]\nfile = "x.rb"\n'),
      undefined,
    );
    assert.equal(siteDirFromToml('[site]\ntitle = "UAV"\n'), undefined);
  });

  it("answers undefined when the file sets no [site] dir", () => {
    assert.equal(siteDirFromToml("[source]\ndir = \"model\"\n"), undefined);
  });
});

describe("loadManifest", () => {
  let dir: string;
  beforeEach(() => {
    dir = fs.mkdtempSync(path.join(os.tmpdir(), "manifest-"));
  });
  afterEach(() => {
    fs.rmSync(dir, { recursive: true, force: true });
  });

  it("reads the manifest the tool wrote", () => {
    fs.writeFileSync(path.join(dir, "site.json"), JSON.stringify(MANIFEST));
    const m = loadManifest(dir);
    assert.ok(m);
    assert.equal(m.landing, "index.html");
    assert.equal(m.pages.length, 5);
  });

  it("answers undefined when there is none yet — a failing run writes nothing", () => {
    assert.equal(loadManifest(dir), undefined);
  });

  it("answers undefined for a half-written manifest", () => {
    fs.writeFileSync(path.join(dir, "site.json"), '{"generatedAt": "2026-');
    assert.equal(loadManifest(dir), undefined);
  });

  it("answers undefined when the JSON is no manifest", () => {
    fs.writeFileSync(path.join(dir, "site.json"), '{"generatedAt":"2026-12-11T07:02:52Z"}');
    assert.equal(loadManifest(dir), undefined);
  });
});

describe("resolvePage", () => {
  const m = MANIFEST;

  it("answers the page the caret is documented on", () => {
    const p = resolvePage(m, "model/wheels.sysml", 14);
    assert.ok(p);
    assert.equal(p.element, "S::Bike");
  });

  it("answers the nearest representation at or before the caret", () => {
    // between Wheel (6) and Bike (14): Wheel
    const p = resolvePage(m, "model/wheels.sysml", 10);
    assert.ok(p);
    assert.equal(p.element, "S::Wheel");
  });

  it("before every entry, the file's first documented element", () => {
    const p = resolvePage(m, "model/wheels.sysml", 1);
    assert.ok(p);
    assert.equal(p.element, "S::Wheel");
  });

  // Pages that show one inherited representation share its location
  // (PG-7); the tree's first entry wins, so the resolution is
  // deterministic.
  it("among entries sharing a location, the first in tree order", () => {
    const p = resolvePage(m, "model/wheels.sysml", 6);
    assert.ok(p);
    assert.equal(p.element, "S::Wheel");
  });

  it("answers the file's first documented element without a caret", () => {
    const p = resolvePage(m, "model/wheels.sysml");
    assert.ok(p);
    assert.equal(p.element, "S::Wheel");
  });

  it("resolves relative and absolute file names to the same page", () => {
    const abs = path.join("/work", "model", "wheels.sysml");
    const p = resolvePage({ ...m, pages: m.pages.map((q) => ({ ...q, file: abs })) }, abs, 14);
    assert.ok(p);
    assert.equal(p.element, "S::Bike");
  });

  it("answers undefined when no page shows this document", () => {
    assert.equal(resolvePage(m, "model/none.sysml", 1), undefined);
    assert.equal(resolvePage(m, "/etc/passwd"), undefined);
  });
});
