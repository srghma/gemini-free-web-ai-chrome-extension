import * as fs from "node:fs";
import * as path from "node:path";

const BUILD_DIR = path.resolve(import.meta.dirname, "../../../build");

export function serveStaticUi(req: Request): Response {
  if (!fs.existsSync(BUILD_DIR)) {
    return new Response(
      `<html><body style="background:#09090b;color:#e4e4e7;font-family:monospace;padding:2rem">
				<h2>Gemini Bridge Web UI not built yet</h2>
				<p>Run <code>bun --cwd server run build</code> or start dev mode with <code>bun --cwd server run dev</code> (UI on Vite port, WS on <code>ws://localhost:5173/ui</code>).</p>
			</body></html>`,
      { status: 200, headers: { "Content-Type": "text/html; charset=utf-8" } },
    );
  }

  const url = new URL(req.url);
  const rel = url.pathname.replace(/^\/+/, "") || "index.html";
  let filePath = path.resolve(BUILD_DIR, rel);

  if (
    !filePath.startsWith(BUILD_DIR) ||
    !fs.existsSync(filePath) ||
    fs.statSync(filePath).isDirectory()
  ) {
    filePath = path.join(BUILD_DIR, "index.html");
  }

  if (!fs.existsSync(filePath)) {
    return new Response("Not Found", { status: 404 });
  }

  return new Response(Bun.file(filePath));
}
