import * as fs from "node:fs";
import * as os from "node:os";
import * as path from "node:path";
import { normalizeFileContent } from "../../../../shared/mdExtractor";
import type { PlannedWriteItem } from "../../../../shared/types";
import { getDefaultWorkDir } from "./env";
import type { ExecutionResult, TabSession } from "./types";

function expandHome(raw: string): string {
  if (raw === "~") return os.homedir();
  if (raw.startsWith("~/")) return path.join(os.homedir(), raw.slice(2));
  return raw;
}

export function resolveSessionPath(session: TabSession | undefined, pathStr: string): string {
  const cleaned = pathStr.trim().replace(/^['"]|['"]$/g, "");
  const expanded = expandHome(cleaned);
  if (path.isAbsolute(expanded)) return path.resolve(expanded);
  const base = session?.cwd || getDefaultWorkDir();
  return path.resolve(base, expanded);
}

export function listDirectories(session: TabSession | undefined, partialPath: string): string[] {
  const baseDir = session?.cwd || getDefaultWorkDir();
  const raw = partialPath.trim();

  let searchDir: string;
  let prefix = "";
  let displayBase = "";

  if (!raw) {
    searchDir = baseDir;
  } else {
    const expanded = expandHome(raw);
    const isTilde = raw.startsWith("~");
    if (
      raw.endsWith("/") ||
      (path.isAbsolute(expanded) &&
        fs.existsSync(expanded) &&
        fs.statSync(expanded).isDirectory() &&
        raw === expanded)
    ) {
      searchDir = path.isAbsolute(expanded) ? expanded : path.resolve(baseDir, expanded);
      displayBase = raw.endsWith("/") ? raw : `${raw}/`;
    } else {
      const parentPart = path.dirname(raw);
      prefix = path.basename(raw);
      if (isTilde) {
        searchDir = expandHome(parentPart === "." ? "~" : parentPart);
        displayBase = parentPart === "." ? "~/" : `${parentPart}/`;
      } else if (path.isAbsolute(expanded)) {
        searchDir = path.dirname(expanded) || "/";
        displayBase = searchDir === "/" ? "/" : `${searchDir}/`;
      } else {
        searchDir = parentPart === "." ? baseDir : path.resolve(baseDir, parentPart);
        displayBase = parentPart === "." ? "" : `${parentPart}/`;
      }
    }
  }

  if (!fs.existsSync(searchDir) || !fs.statSync(searchDir).isDirectory()) return [];

  try {
    return fs
      .readdirSync(searchDir, { withFileTypes: true })
      .filter((e) => e.isDirectory())
      .filter((e) => !e.name.startsWith(".") || prefix.startsWith("."))
      .filter((e) => !prefix || e.name.startsWith(prefix))
      .sort((a, b) => a.name.localeCompare(b.name))
      .slice(0, 30)
      .map((e) => `${displayBase}${e.name}/`);
  } catch {
    return [];
  }
}

export function executeCd(session: TabSession, targetDir: string): ExecutionResult {
  try {
    const resolved = resolveSessionPath(session, targetDir);
    if (!fs.existsSync(resolved)) {
      return {
        output: `[e]Directory does not exist: ${targetDir}`,
        timedOut: false,
        exitCode: 1,
      };
    }
    if (!fs.statSync(resolved).isDirectory()) {
      return {
        output: `[e]Target is not a directory: ${targetDir}`,
        timedOut: false,
        exitCode: 1,
      };
    }
    session.cwd = resolved;
    return { output: "", timedOut: false, exitCode: 0 };
  } catch (err) {
    return { output: `[e]${String(err)}`, timedOut: false, exitCode: 1 };
  }
}

export function executeWriteFile(
  session: TabSession | undefined,
  pathStr: string,
  content: string,
): ExecutionResult {
  try {
    const resolved = resolveSessionPath(session, pathStr);
    if (fs.existsSync(resolved) && fs.statSync(resolved).isDirectory()) {
      return {
        output: `[e]Target path is a directory: ${resolved}`,
        timedOut: false,
        exitCode: 1,
      };
    }

    const normalized = normalizeFileContent(content);
    const sizeBytes = Buffer.byteLength(normalized, "utf-8");

    let action = "CREATE";
    if (fs.existsSync(resolved)) {
      const existing = fs.readFileSync(resolved, "utf-8").replace(/\r\n/g, "\n");
      if (existing === normalized) {
        return {
          output: `UNCHANGED: ${resolved} (${sizeBytes} B)`,
          timedOut: false,
          exitCode: 0,
        };
      }
      action = "UPDATE";
    }

    fs.mkdirSync(path.dirname(resolved), { recursive: true });
    fs.writeFileSync(resolved, normalized, "utf-8");
    return {
      output: `${action}: ${resolved} (${sizeBytes} B)`,
      timedOut: false,
      exitCode: 0,
    };
  } catch (err) {
    return { output: `[e]${String(err)}`, timedOut: false, exitCode: 1 };
  }
}

export function executeDeleteFile(
  session: TabSession | undefined,
  pathStr: string,
): ExecutionResult {
  try {
    const resolved = resolveSessionPath(session, pathStr);
    if (!fs.existsSync(resolved)) {
      return { output: `MISSING: ${resolved}`, timedOut: false, exitCode: 0 };
    }
    if (fs.lstatSync(resolved).isDirectory()) {
      return {
        output: `[e]Target path is a directory: ${resolved}`,
        timedOut: false,
        exitCode: 1,
      };
    }
    fs.unlinkSync(resolved);
    return { output: `DELETED: ${resolved}`, timedOut: false, exitCode: 0 };
  } catch (err) {
    return { output: `[e]${String(err)}`, timedOut: false, exitCode: 1 };
  }
}

export function planWriteFiles(
  session: TabSession | undefined,
  items: Array<{ relativePath?: string; path?: string; content?: string }>,
): PlannedWriteItem[] {
  const planned: PlannedWriteItem[] = [];
  for (const item of items) {
    const relativePath = (item.relativePath ?? item.path ?? "").trim();
    const content = item.content ?? "";
    if (!relativePath) continue;

    const fullPath = resolveSessionPath(session, relativePath);
    const normalizedNewContent = normalizeFileContent(content);
    const sizeBytes = Buffer.byteLength(normalizedNewContent, "utf-8");

    let existingContent = "";
    let action: PlannedWriteItem["action"] = "CREATE";
    if (fs.existsSync(fullPath)) {
      if (fs.statSync(fullPath).isDirectory()) {
        action = "ERROR";
      } else {
        existingContent = fs.readFileSync(fullPath, "utf-8").replace(/\r\n/g, "\n");
        action = existingContent === normalizedNewContent ? "UNCHANGED" : "UPDATE";
      }
    }

    planned.push({
      relativePath,
      fullPath,
      content,
      normalizedNewContent,
      existingContent,
      action,
      sizeBytes,
    });
  }
  return planned;
}

export function applyWriteFiles(
  session: TabSession | undefined,
  items: Array<{ relativePath?: string; path?: string; content?: string }>,
): Array<{ relativePath: string; ok: boolean; output: string }> {
  return items
    .map((item) => ({
      relativePath: (item.relativePath ?? item.path ?? "").trim(),
      content: item.content ?? "",
    }))
    .filter((item) => item.relativePath.length > 0)
    .map((item) => {
      const res = executeWriteFile(session, item.relativePath, item.content);
      return {
        relativePath: item.relativePath,
        ok: res.exitCode === 0,
        output: res.output,
      };
    });
}
