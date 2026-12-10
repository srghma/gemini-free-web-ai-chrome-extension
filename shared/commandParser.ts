import type { ExtractedTurn, ParsedCommand, SupportedExecLang } from "./types";

export type { SupportedExecLang };

export interface CommandParseOptions {
  allowEmptyLangExecute?: boolean;
  defaultEmptyLang?: SupportedExecLang;
}

export const DEFAULT_EMPTY_LANG_EXECUTE: SupportedExecLang = "python";

export function getCommandParseOptions(_provider?: string): CommandParseOptions {
  return {
    allowEmptyLangExecute: true,
    defaultEmptyLang: DEFAULT_EMPTY_LANG_EXECUTE,
  };
}

const DEFAULT_COMMAND_TIMEOUT = "1h";

const EXEC_LANG_ALIASES: Record<string, SupportedExecLang> = {
  python: "python",
  py: "python",
  python3: "python",
  bash: "bash",
  sh: "bash",
  shell: "bash",
  zsh: "bash",
  bun: "bun",
  ts: "bun",
  typescript: "bun",
  js: "bun",
  javascript: "bun",
  node: "node",
  nodejs: "node",
};

const FENCE_LANG_MAP: Record<string, ParsedCommand["lang"]> = {
  ...EXEC_LANG_ALIASES,
};

const CD_SPACE_RE = /^CD\s+['"]?([^'"\r\n]+?)['"]?$/i;
const DELETE_RE = /^DELETE\s+['"]?([^\s'"`\r\n]+)['"]?$/i;
const WRITE_SIMPLE_RE = /^WRITE(?:\s+TO)?\s+['"]?([^\s'"`\r\n]+)['"]?$/i;
const EXEC_TRIGGER_RE = /^EXECUTE(?:\(timeout=([0-9]+(?:\.[0-9]+)?[smhd]?)\))?$/i;
const EXEC_INLINE_SEARCH_RE = /EXECUTE(?:\(timeout=([0-9]+(?:\.[0-9]+)?[smhd]?)\))?/gi;

export function normalizeSupportedLanguage(raw: string | null | undefined): SupportedExecLang | null {
  if (!raw) return null;
  return EXEC_LANG_ALIASES[raw.trim().toLowerCase()] ?? null;
}

function resolveExecLang(
  fenceLang: string,
  options?: CommandParseOptions,
): SupportedExecLang | null {
  const trimmed = fenceLang.trim().toLowerCase();
  if (!trimmed) {
    if (options?.allowEmptyLangExecute === false) return null;
    return options?.defaultEmptyLang ?? DEFAULT_EMPTY_LANG_EXECUTE;
  }
  const mapped = FENCE_LANG_MAP[trimmed];
  if (mapped === "python" || mapped === "bash" || mapped === "bun" || mapped === "node") {
    return mapped;
  }
  return "python";
}

export function cleanExtractedCode(code: string): string {
  return code
    .replace(/^```[a-zA-Z0-9_-]*\r?\n/i, "")
    .replace(/\r?\n```$/, "")
    .trim();
}

export function extractCommandsFromText(
  text: string,
  options?: CommandParseOptions,
): ParsedCommand[] {
  if (!text) return [];

  const commands: ParsedCommand[] = [];
  const lines = text.replace(/\r\n/g, "\n").split("\n");

  let inFence = false;
  let fenceLang = "";
  let fenceLines: string[] = [];
  let pendingExec: { timeout: string } | null = null;
  let pendingWritePath: string | null = null;

  for (const line of lines) {
    const trimmed = line.trim();

    if (inFence) {
      if (/^```\s*$/.test(trimmed)) {
        const code = fenceLines.join("\n").trim();
        if (pendingWritePath !== null) {
          commands.push({
            lang: "write_file",
            timeout: "10s",
            code,
            rawTrigger: "WRITE",
            path: pendingWritePath,
          });
          pendingWritePath = null;
        } else if (pendingExec) {
          if (code) {
            const lang = resolveExecLang(fenceLang, options);
            if (lang) {
              commands.push({
                lang,
                timeout: pendingExec.timeout,
                code,
                rawTrigger: "EXECUTE",
                path: "",
              });
            }
          }
          pendingExec = null;
        }
        inFence = false;
        fenceLang = "";
        fenceLines = [];
      } else {
        fenceLines.push(line);
      }
      continue;
    }

    if (trimmed.startsWith("```")) {
      inFence = true;
      fenceLang = trimmed.slice(3).trim().toLowerCase();
      fenceLines = [];
      continue;
    }

    if (trimmed === "IGNORE_PREV") {
      if (pendingExec) pendingExec = null;
      else if (pendingWritePath !== null) pendingWritePath = null;
      else if (commands.length > 0) commands.pop();
      continue;
    }

    if (!trimmed) continue;

    const mCd = trimmed.match(CD_SPACE_RE);
    if (mCd?.[1]) {
      pendingExec = null;
      pendingWritePath = null;
      commands.push({
        lang: "cd",
        timeout: "10s",
        code: mCd[1].trim(),
        rawTrigger: "CD",
        path: "",
      });
      continue;
    }

    const mDel = trimmed.match(DELETE_RE);
    if (mDel?.[1]) {
      pendingExec = null;
      pendingWritePath = null;
      commands.push({
        lang: "delete_file",
        timeout: "10s",
        code: "",
        rawTrigger: "DELETE",
        path: mDel[1].trim(),
      });
      continue;
    }

    const mWrite = trimmed.match(WRITE_SIMPLE_RE);
    if (mWrite?.[1]) {
      pendingExec = null;
      pendingWritePath = mWrite[1].trim();
      continue;
    }

    const mExec = trimmed.match(EXEC_TRIGGER_RE);
    if (mExec) {
      pendingWritePath = null;
      pendingExec = { timeout: mExec[1] || DEFAULT_COMMAND_TIMEOUT };
      continue;
    }

    pendingExec = null;
    pendingWritePath = null;
  }

  return commands;
}

export function extractCommandsFromTurn(
  turn: ExtractedTurn,
  options?: CommandParseOptions,
): ParsedCommand[] {
  const chat = turn.chatContent ?? "";
  const direct = extractCommandsFromText(chat, options);
  if (direct.length > 0) return direct;

  const triggers = Array.from(chat.matchAll(EXEC_INLINE_SEARCH_RE));
  if (triggers.length > 0 && turn.codeBlocks.length > 0) {
    const paired: ParsedCommand[] = [];
    for (let i = 0; i < triggers.length; i += 1) {
      const m = triggers[i];
      const cb = turn.codeBlocks[i];
      if (!m || !cb) continue;
      const code = cleanExtractedCode(cb.code);
      const lang = resolveExecLang(cb.language, options);
      if (code && lang) {
        paired.push({
          lang,
          timeout: m[1] || DEFAULT_COMMAND_TIMEOUT,
          code,
          rawTrigger: "EXECUTE",
          path: "",
        });
      }
    }
    if (paired.length > 0) return paired;
  }

  let synthesized = chat;
  for (const cb of turn.codeBlocks) {
    synthesized += `\n\`\`\`${cb.language}\n${cb.code}\n\`\`\`\n`;
  }
  return extractCommandsFromText(synthesized, options);
}

export function hasExecutableCommands(text: string, options?: CommandParseOptions): boolean {
  return extractCommandsFromText(text, options).length > 0;
}
