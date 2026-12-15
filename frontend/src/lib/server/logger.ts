import * as fs from "node:fs";
import * as path from "node:path";
import type { LogRotationConfig } from "../../../../shared/types";
import { REPO_ROOT } from "./env";
import { loadSettings } from "./settings";

const TMP_LOGS_DIR = "/tmp/gemini_bridge_logs";
const MAX_PROMPT_OUTPUT_CHARS = 8000;
const MAX_KEPT_LOGS = 20;
const SCAN_CHUNK_BYTES = 64 * 1024;

interface FileStats {
  lines: number;
  chars: number;
}

const fileStatsMap = new Map<string, FileStats>();

function getLogFilePath(): string {
  return process.env.GEMINI_BRIDGE_LOG_FILE || path.join(REPO_ROOT, "bridge_execution.log");
}

function getRawLogFilePath(): string {
  return process.env.GEMINI_BRIDGE_RAW_LOG_FILE || path.join(REPO_ROOT, "bridge_websocket_raw.log");
}

export function resetLogTrackerForTests(): void {
  fileStatsMap.clear();
}

function initFileStats(filePath: string): FileStats {
  if (!fs.existsSync(filePath)) return { lines: 0, chars: 0 };
  const st = fs.statSync(filePath);
  if (st.size === 0) return { lines: 0, chars: 0 };

  const buf = Buffer.allocUnsafe(Math.min(SCAN_CHUNK_BYTES, st.size));
  const fd = fs.openSync(filePath, "r");
  let lines = 0;
  try {
    let offset = 0;
    while (offset < st.size) {
      const bytesRead = fs.readSync(fd, buf, 0, buf.length, offset);
      if (bytesRead <= 0) break;
      for (let i = 0; i < bytesRead; i += 1) {
        if (buf[i] === 10) lines += 1;
      }
      offset += bytesRead;
    }
  } finally {
    fs.closeSync(fd);
  }
  return { lines, chars: st.size };
}

function rotateLogFile(filePath: string, maxBackups: number): void {
  if (maxBackups <= 0) {
    if (fs.existsSync(filePath)) {
      fs.truncateSync(filePath, 0);
    }
    return;
  }

  const oldest = `${filePath}.${maxBackups}`;
  if (fs.existsSync(oldest)) {
    fs.rmSync(oldest, { force: true });
  }
  for (let i = maxBackups - 1; i >= 1; i -= 1) {
    const src = `${filePath}.${i}`;
    const dst = `${filePath}.${i + 1}`;
    if (fs.existsSync(src)) {
      fs.renameSync(src, dst);
    }
  }
  if (fs.existsSync(filePath)) {
    fs.renameSync(filePath, `${filePath}.1`);
  }
}

function countNewlines(text: string): number {
  let count = 0;
  for (let i = 0; i < text.length; i += 1) {
    if (text.charCodeAt(i) === 10) count += 1;
  }
  return count;
}

export function appendWithRotation(
  filePath: string,
  chunk: string,
  config?: LogRotationConfig,
): void {
  const resolved = path.resolve(filePath);
  const rotation = config ?? loadSettings().logRotation;
  let stats = fileStatsMap.get(resolved);
  if (!stats) {
    stats = initFileStats(resolved);
    fileStatsMap.set(resolved, stats);
  }

  if (stats.lines >= rotation.maxLines || stats.chars >= rotation.maxChars) {
    rotateLogFile(resolved, rotation.maxBackups);
    stats.lines = 0;
    stats.chars = 0;
  }

  fs.mkdirSync(path.dirname(resolved), { recursive: true });
  fs.appendFileSync(resolved, chunk, "utf-8");
  stats.lines += countNewlines(chunk);
  stats.chars += Buffer.byteLength(chunk, "utf-8");
}

export function logToFile(entry: string): void {
  try {
    const ts = new Date().toISOString().replace("T", " ").slice(0, 19);
    appendWithRotation(getLogFilePath(), `[${ts}] ${entry}\n`);
  } catch {
    // Ignore log file write errors
  }
}

export function logRawWs(direction: string, tabId: string, message: string): void {
  try {
    const ts = new Date().toISOString().replace("T", " ").slice(0, 23);
    appendWithRotation(
      getRawLogFilePath(),
      `[${ts}] [${direction}] [${tabId || "unknown"}] ${message}\n`,
    );
  } catch {
    // Ignore raw ws log write errors
  }
}

function pruneOldLogs(maxFiles = MAX_KEPT_LOGS): void {
  try {
    const entries = fs
      .readdirSync(TMP_LOGS_DIR)
      .filter((name) => name.startsWith("cmd_") && name.endsWith(".log"))
      .map((name) => {
        const full = path.join(TMP_LOGS_DIR, name);
        return { full, mtime: fs.statSync(full).mtimeMs };
      })
      .sort((a, b) => a.mtime - b.mtime);

    while (entries.length > maxFiles) {
      const oldest = entries.shift();
      if (oldest) fs.rmSync(oldest.full, { force: true });
    }
  } catch {
    // Ignore prune errors
  }
}

export function saveAndTruncateOutput(lang: string, output: string, tabId = ""): string {
  if (!output) return "";
  let logFile = "";
  try {
    fs.mkdirSync(TMP_LOGS_DIR, { recursive: true });
    const ts = new Date().toISOString().replace(/[:.]/g, "-");
    const tabSuffix = tabId ? `_${tabId}` : "";
    logFile = path.join(TMP_LOGS_DIR, `cmd_${ts}${tabSuffix}_${lang}.log`);
    fs.writeFileSync(logFile, output, "utf-8");
    pruneOldLogs();
  } catch {
    // Ignore tmp log errors
  }

  if (output.length <= MAX_PROMPT_OUTPUT_CHARS) return output;

  const headLen = 3500;
  const midLen = 1000;
  const tailLen = 3500;
  const head = output.slice(0, headLen);
  const midStart = Math.max(headLen, Math.floor(output.length / 2) - Math.floor(midLen / 2));
  const mid = output.slice(midStart, midStart + midLen);
  const tail = output.slice(-tailLen);

  return (
    `${head}\n\n` +
    `--- [OUTPUT TRUNCATED: ${output.length} chars total. Showing first ${headLen}, middle ${midLen}, and last ${tailLen} chars. Full log saved to: ${logFile}] ---\n\n` +
    `${mid}\n\n--- [... middle omitted ...] ---\n\n${tail}`
  );
}

export async function triggerDesktopNotification(title: string, body: string): Promise<void> {
  try {
    const proc = Bun.spawn(["notify-send", "-u", "critical", title, body], {
      stdout: "ignore",
      stderr: "ignore",
    });
    await proc.exited;
  } catch {
    // notify-send is optional
  }
}
