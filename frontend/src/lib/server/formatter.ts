import { saveAndTruncateOutput } from "./logger";
import type { ExecutionResult } from "./types";

const SILENT_ON_SUCCESS = new Set(["CD", "WRITE_FILE", "WRITE", "DELETE_FILE"]);
const ANSI_RE = new RegExp(`${String.fromCharCode(27)}\\[[0-9;?]*[ -/]*[@-~]`, "g");

export function formatExecutionReply(lang: string, res: ExecutionResult, tabId = ""): string {
  const langUpper = (lang || "PYTHON").toUpperCase();
  const cleanOutput = (res.output || "").replace(ANSI_RE, "");
  const output = saveAndTruncateOutput(lang, cleanOutput, tabId);

  if (res.timedOut) {
    return `PREVIOUS_${langUpper}_TIMEOUT\n${output}`.trim();
  }
  if (res.exitCode !== 0) {
    return `PREVIOUS_${langUpper}_ERROR (status=${res.exitCode})\n${output}`.trim();
  }
  if (SILENT_ON_SUCCESS.has(langUpper)) {
    return "";
  }
  return `PREVIOUS_${langUpper}_OUTPUT\n${output}`.trim();
}

export function groupReplies(replies: string[]): string {
  return replies
    .map((r) => r.trim())
    .filter(Boolean)
    .join("\n\n");
}
