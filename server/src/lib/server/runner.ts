import * as fs from "node:fs";
import * as os from "node:os";
import * as path from "node:path";
import { getDefaultWorkDir, getExecutionEnv } from "./env";
import { DEFAULT_MAX_RSS_MB, getProcessTreeRssBytes, killProcessTree } from "./oomGuard";
import type { ExecutionResult } from "./types";

export const DEFAULT_TIMEOUT_MS = 3600 * 1000;
const TIMEOUT_UNITS: Record<string, number> = {
  s: 1000,
  m: 60 * 1000,
  h: 3600 * 1000,
  d: 86400 * 1000,
};

export function parseTimeoutMs(val: string | undefined, fallbackMs = DEFAULT_TIMEOUT_MS): number {
  if (!val) return fallbackMs;
  const match = val
    .trim()
    .toLowerCase()
    .match(/^([0-9]+(?:\.[0-9]+)?)([smhd])?$/);
  if (!match?.[1]) return fallbackMs;
  const num = Number.parseFloat(match[1]);
  const unit = match[2] ?? "s";
  return Math.round(num * (TIMEOUT_UNITS[unit] ?? 1000));
}

export function formatInterleaved(segments: Array<[streamType: "o" | "e", text: string]>): string {
  const out: string[] = [];
  let current: "o" | "e" | null = null;
  let isFirst = true;

  for (const [streamType, text] of segments) {
    if (!text) continue;
    if (current !== streamType) {
      if (!(isFirst && streamType === "o")) {
        out.push(`[${streamType}]`);
      }
      current = streamType;
      isFirst = false;
    }
    out.push(text);
  }
  return out.join("");
}

export function injectPythonPrelude(code: string): string {
  const lines = code.split(/(?<=\n)/);
  let idx = 0;
  let inDocstring = false;
  let delim = "";

  while (idx < lines.length) {
    const trimmed = (lines[idx] ?? "").trim();
    if (inDocstring) {
      if (trimmed.includes(delim)) inDocstring = false;
      idx += 1;
      continue;
    }
    if (!trimmed || trimmed.startsWith("#")) {
      idx += 1;
      continue;
    }
    if (trimmed.startsWith('"""') || trimmed.startsWith("'''")) {
      delim = trimmed.slice(0, 3);
      if (trimmed.split(delim).length < 3) inDocstring = true;
      idx += 1;
      continue;
    }
    if (trimmed.startsWith("from __future__ import")) {
      idx += 1;
      continue;
    }
    break;
  }

  const prelude = "import os, sys, ailib\nfrom pathlib import Path\n";
  return lines.slice(0, idx).join("") + prelude + lines.slice(idx).join("");
}

async function readStreamChunks(
  stream: ReadableStream<Uint8Array> | null,
  streamType: "o" | "e",
  segments: Array<["o" | "e", string]>,
  onChunk?: (streamType: "o" | "e", text: string) => void,
): Promise<void> {
  if (!stream) return;
  const reader = stream.getReader();
  const decoder = new TextDecoder();
  while (true) {
    const { value, done } = await reader.read();
    if (done) break;
    const text = decoder.decode(value, { stream: true });
    if (text) {
      segments.push([streamType, text]);
      onChunk?.(streamType, text);
    }
  }
  const tail = decoder.decode();
  if (tail) {
    segments.push([streamType, tail]);
    onChunk?.(streamType, tail);
  }
}

export async function runSubprocessInterleaved(
  cmd: string[],
  cwd: string,
  timeoutMs: number,
  onChunk?: (streamType: "o" | "e", text: string) => void,
  maxRssMb = DEFAULT_MAX_RSS_MB,
): Promise<ExecutionResult> {
  const proc = Bun.spawn(cmd, {
    cwd,
    env: getExecutionEnv(),
    stdin: "ignore",
    stdout: "pipe",
    stderr: "pipe",
  });

  const segments: Array<["o" | "e", string]> = [];
  let timedOut = false;
  let oomKilled = false;
  const maxRssBytes = maxRssMb * 1024 * 1024;

  const timeoutTimer = setTimeout(() => {
    timedOut = true;
    killProcessTree(proc.pid);
  }, timeoutMs);

  const rssTimer =
    maxRssMb > 0
      ? setInterval(() => {
          const rssBytes = getProcessTreeRssBytes(proc.pid);
          if (rssBytes > maxRssBytes) {
            oomKilled = true;
            const rssMb = Math.floor(rssBytes / (1024 * 1024));
            const msg = `\nOOM_GUARD: Killed process tree (${rssMb} MB RSS > ${maxRssMb} MB limit)\n`;
            segments.push(["e", msg]);
            onChunk?.("e", msg);
            killProcessTree(proc.pid);
          }
        }, 500)
      : null;

  try {
    const [exitCode] = await Promise.all([
      proc.exited,
      readStreamChunks(proc.stdout, "o", segments, onChunk),
      readStreamChunks(proc.stderr, "e", segments, onChunk),
    ]);

    return {
      output: formatInterleaved(segments),
      timedOut,
      exitCode: timedOut ? 124 : oomKilled ? 137 : exitCode,
    };
  } finally {
    clearTimeout(timeoutTimer);
    if (rssTimer) clearInterval(rssTimer);
  }
}

export async function executeTask(
  lang: string,
  code: string,
  timeoutMs = DEFAULT_TIMEOUT_MS,
  cwd?: string,
  onChunk?: (streamType: "o" | "e", text: string) => void,
): Promise<ExecutionResult> {
  const extMap: Record<string, string> = {
    python: ".py",
    bash: ".sh",
    bun: ".ts",
    node: ".js",
  };
  const suffix = extMap[lang] ?? ".sh";
  const effectiveCode = lang === "python" ? injectPythonPrelude(code) : code;
  const tmpPath = path.join(
    os.tmpdir(),
    `gemini_bridge_${Date.now()}_${Math.random().toString(36).slice(2, 8)}${suffix}`,
  );

  fs.writeFileSync(tmpPath, effectiveCode, "utf-8");

  try {
    const shell = Bun.which("bash") ? "bash" : "sh";
    const nodeCmd = Bun.which("node") ? ["node", tmpPath] : ["bun", "run", tmpPath];
    const cmdMap: Record<string, string[]> = {
      python: ["python3", tmpPath],
      bun: ["bun", "run", tmpPath],
      node: nodeCmd,
      bash: [shell, tmpPath],
    };
    const cmd = cmdMap[lang] ?? [shell, tmpPath];
    return await runSubprocessInterleaved(cmd, cwd || getDefaultWorkDir(), timeoutMs, onChunk);
  } catch (err) {
    return { output: `[e]${String(err)}`, timedOut: false, exitCode: 1 };
  } finally {
    fs.rmSync(tmpPath, { force: true });
  }
}
