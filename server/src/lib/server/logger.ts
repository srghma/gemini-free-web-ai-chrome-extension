import * as fs from "node:fs";
import * as path from "node:path";
import { REPO_ROOT } from "./env";

const LOG_FILE_PATH = path.join(REPO_ROOT, "bridge_execution.log");
const RAW_LOG_FILE_PATH = path.join(REPO_ROOT, "bridge_websocket_raw.log");
const TMP_LOGS_DIR = "/tmp/gemini_bridge_logs";
const MAX_PROMPT_OUTPUT_CHARS = 8000;
const MAX_KEPT_LOGS = 20;

export function logToFile(entry: string): void {
  try {
    const ts = new Date().toISOString().replace("T", " ").slice(0, 19);
    fs.appendFileSync(LOG_FILE_PATH, `[${ts}] ${entry}\n`, "utf-8");
  } catch {
    // Ignore log file write errors
  }
}

export function logRawWs(direction: string, tabId: string, message: string): void {
  try {
    const ts = new Date().toISOString().replace("T", " ").slice(0, 23);
    fs.appendFileSync(
      RAW_LOG_FILE_PATH,
      `[${ts}] [${direction}] [${tabId || "unknown"}] ${message}\n`,
      "utf-8",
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
