import { type Except, Except_error, Except_isOk, Except_ok } from "../core/types";
import { parseToolCallCommandsFromTurn } from "./toolCallMapper";
import { xmlToMarkdown } from "./xmlProtocol";
export { xmlToMarkdown } from "./xmlProtocol";
export {
  type ToolCallMapError,
  parseToolCallCommandsFromTurn,
  toolCallToCommand,
  toolCallsToCommands,
} from "./toolCallMapper";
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

// Parsing failures are modelled as a tagged union so callers can branch
// exhaustively (see PLAN.md "No exceptions for control flow"). Finding zero
// commands is NOT a failure — it is `Except_ok([])`. The only true parse
// failures are empty input and a fence that never closes.
export type CommandParseError =
  | { type: "empty-input" }
  | { type: "unterminated-fence"; fenceLang: string; partialCommands: ParsedCommand[] };

export function normalizeSupportedLanguage(
  raw: string | null | undefined,
): SupportedExecLang | null {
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

export function parseCommands(
  text: string,
  options?: CommandParseOptions,
): Except<CommandParseError, ParsedCommand[]> {
  if (!text || text.trim().length === 0) {
    return Except_error({ type: "empty-input" });
  }

  const normalized = xmlToMarkdown(text);
  const commands: ParsedCommand[] = [];
  const lines = normalized.replace(/\r\n/g, "\n").split("\n");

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

  if (inFence) {
    return Except_error({
      type: "unterminated-fence",
      fenceLang,
      partialCommands: commands,
    });
  }
  return Except_ok(commands);
}

// ---------------------------------------------------------------------------
// Turn parsing

function parseCommandsFromTurnMarkdown(
  turn: ExtractedTurn,
  options?: CommandParseOptions,
): Except<CommandParseError, ParsedCommand[]> {
  const chat = turn.chatContent ?? "";

  const direct = parseCommands(chat, options);
  const directList =
    direct.t === "ok"
      ? direct.v
      : direct.error.type === "unterminated-fence"
        ? direct.error.partialCommands
        : [];
  if (directList.length > 0) return Except_ok(directList);

  // Positional pairing is only safe when every trigger is a *bare* EXECUTE
  // line (never a prose mention like "I'll EXECUTE that") AND the trigger
  // count equals the code-block count. Any other shape falls through to the
  // synthesized path, where parseCommands requires EXECUTE to sit on its own
  // line immediately before the fence.
  const triggerLines: { timeout: string }[] = [];
  for (const rawLine of chat.split("\n")) {
    const m = rawLine.trim().match(EXEC_TRIGGER_RE);
    if (m) triggerLines.push({ timeout: m[1] || DEFAULT_COMMAND_TIMEOUT });
  }
  if (triggerLines.length > 0 && triggerLines.length === turn.codeBlocks.length) {
    const paired: ParsedCommand[] = [];
    for (let k = 0; k < triggerLines.length; k += 1) {
      const trig = triggerLines[k];
      const cb = turn.codeBlocks[k];
      if (!trig || !cb) continue;
      const code = cleanExtractedCode(cb.code);
      const lang = resolveExecLang(cb.language, options);
      if (code && lang) {
        paired.push({
          lang,
          timeout: trig.timeout,
          code,
          rawTrigger: "EXECUTE",
          path: "",
        });
      }
    }
    if (paired.length > 0) return Except_ok(paired);
  }

  let synthesized = chat;
  for (const cb of turn.codeBlocks) {
    synthesized += `\n\`\`\`${cb.language}\n${cb.code}\n\`\`\`\n`;
  }
  return parseCommands(synthesized, options);
}

function collectCommands(r: Except<CommandParseError, ParsedCommand[]>): ParsedCommand[] {
  if (Except_isOk(r)) return r.v;
  if (r.error.type === "unterminated-fence") return r.error.partialCommands;
  return [];
}

/**
 * Parse the commands the model asked us to run.
 *
 * Tries the native markdown protocol first (EXECUTE/WRITE/CD/DELETE, plus
 * their XML-tag variants — see `xmlToMarkdown`), and falls back to the
 * emulated `tool_calls` protocol (```tool_calls JSON blocks) when the reply
 * contains no markdown commands. Both protocols share the same return shape
 * so downstream dispatch is identical.
 */
export function parseCommandsFromTurn(
  turn: ExtractedTurn,
  options?: CommandParseOptions,
): Except<CommandParseError, ParsedCommand[]> {
  const markdownResult = parseCommandsFromTurnMarkdown(turn, options);
  if (collectCommands(markdownResult).length > 0) return markdownResult;

  const toolCallCommands = parseToolCallCommandsFromTurn(turn);
  if (toolCallCommands.length > 0) return Except_ok(toolCallCommands);

  return markdownResult;
}

export function hasExecutableCommands(text: string, options?: CommandParseOptions): boolean {
  const result = parseCommands(text, options);
  if (result.t === "ok") return result.v.length > 0;
  return result.error.type === "unterminated-fence" && result.error.partialCommands.length > 0;
}
