// The preview's static server (EX-6): the site folder served on a
// localhost port, the WEBrick role of the command line's -serve in the
// extension's Node side. Files under the site folder, index.html for a
// folder path, 404 for the rest; no caching, so the panel's reload
// always shows the site as it now is.

import * as fs from "fs";
import * as http from "http";
import * as path from "path";

const Mime: Record<string, string> = {
  ".html": "text/html; charset=utf-8",
  ".css": "text/css; charset=utf-8",
  ".js": "text/javascript; charset=utf-8",
  ".json": "application/json; charset=utf-8",
  ".svg": "image/svg+xml",
  ".png": "image/png",
  ".ico": "image/x-icon",
  ".txt": "text/plain; charset=utf-8",
  ".woff2": "font/woff2",
};

export interface Served {
  url: string;
  close(): Promise<void>;
}

// startServer serves siteDir on port; it answers once the server
// listens. The URL is http://localhost:<port>/ — the address the
// extension's canonical links carry (CFG-5's preview link).
export function startServer(siteDir: string, port: number): Promise<Served> {
  const root = path.resolve(siteDir);
  return new Promise((resolve, reject) => {
    const server = http.createServer((req, res) => {
      try {
        answer(req, res, root);
      } catch {
        res.writeHead(500).end();
      }
    });
    server.once("error", reject);
    server.listen(port, "127.0.0.1", () => {
      resolve({
        url: `http://localhost:${(server.address() as { port: number }).port}/`,
        close: () => new Promise((done) => server.close(() => done())),
      });
    });
  });
}

function answer(req: http.IncomingMessage, res: http.ServerResponse, root: string): void {
  if (req.method !== "GET" && req.method !== "HEAD") {
    res.writeHead(405).end();
    return;
  }
  const url = new URL(req.url ?? "/", "http://localhost");
  // The site's paths are slash paths under the site root; %2B stays a
  // plus (the pages' own escaping, Tree.href's rule) and traversal is
  // refused by the startsWith check.
  let rel = decodeURIComponent(url.pathname);
  let file = path.join(root, rel);
  if (fs.existsSync(file) && fs.statSync(file).isDirectory()) {
    file = path.join(file, "index.html");
    rel = path.join(rel, "index.html");
  }
  if (!path.resolve(file).startsWith(root + path.sep) || !fs.existsSync(file) || !fs.statSync(file).isFile()) {
    res.writeHead(404, { "content-type": "text/plain; charset=utf-8" });
    res.end("not found");
    return;
  }
  const type = Mime[path.extname(file).toLowerCase()] ?? "application/octet-stream";
  res.writeHead(200, { "content-type": type, "cache-control": "no-cache" });
  if (req.method === "HEAD") {
    res.end();
    return;
  }
  fs.createReadStream(file).pipe(res);
}
