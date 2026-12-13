import {
  type Except,
  Except_error,
  Except_isOk,
  Except_ok,
  Option_isNone,
  Option_isSome,
  type Option,
  Option_none,
  Option_some,
} from "../core/types";
import { type ToolCall, parseToolCalls } from "./toolCalls";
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

/**
 * Translate the XML-tag command protocol into the equivalent markdown
 * protocol so the existing parser handles both forms:
 *
 *   <EXECUTE>…</EXECUTE>            →  EXECUTE
 *   <EXECUTE timeout=5m>…</EXECUTE> →  EXECUTE(timeout=5m)
 *   <WRITE path>…</WRITE>           →  WRITE path
 *   <DELETE>path</DELETE>           →  DELETE path
 *   <CD>path</CD>                   →  CD path
 *
 * Both fenced and fenceless payloads (including single-line tags) are supported;
 * outer fenced code blocks are left untouched so a model can safely *display*
 * the protocol as an example.
 */
type XmlBlockState = {
  tag: "EXECUTE" | "WRITE";
  lang: "python" | "text";
  body: string[];
  inBodyFence: boolean;
  useStandaloneClose: boolean;
};

const XML_EXEC_SINGLE_RE =
  /^[ \t]*<EXECUTE(?:\s+timeout=["']?([^"'\s>]+)["']?)?\s*>(.*)<\/EXECUTE\s*>[ \t]*$/i;
const XML_WRITE_SINGLE_RE = /^[ \t]*<WRITE\s+([^\s>]+?)\s*>(.*)<\/WRITE\s*>[ \t]*$/i;
const XML_EXEC_OPEN_RE =
  /^[ \t]*<EXECUTE(?:\s+timeout=["']?([^"'\s>]+)["']?)?\s*>[ \t]*$/i;
const XML_WRITE_OPEN_RE = /^[ \t]*<WRITE\s+([^\s>]+?)\s*>[ \t]*$/i;
const XML_DELETE_RE = /^[ \t]*<DELETE>([^<]+?)<\/DELETE>[ \t]*$/i;
const XML_CD_RE = /^[ \t]*<CD>([^<]+?)<\/CD>[ \t]*$/i;

function hasStandaloneClose(
  lines: string[],
  fromIdx: number,
  tag: "EXECUTE" | "WRITE",
): boolean {
  const closeRe = new RegExp(`^[ \\t]*<\\/${tag}\\s*>[ \\t]*$`, "i");
  let fence = false;
  for (const l of lines.slice(fromIdx)) {
    if (/^\s*```/.test(l)) {
      fence = !fence;
      continue;
    }
    if (fence) continue;
    if (closeRe.test(l)) return true;
    if (XML_EXEC_OPEN_RE.test(l) || XML_WRITE_OPEN_RE.test(l)) return false;
  }
  return false;
}

function flushXmlBody(pending: XmlBlockState, outputLines: string[]): void {
  const firstNonEmpty = pending.body.find((l) => l.trim().length > 0);
  if (firstNonEmpty !== undefined && /^\s*```/.test(firstNonEmpty)) {
    for (const b of pending.body) outputLines.push(b);
  } else {
    outputLines.push(`\`\`\`${pending.lang}`);
    for (const b of pending.body) outputLines.push(b);
    outputLines.push("```");
  }
}

export function xmlToMarkdown(text: string): string {
  const inputLines = text.replace(/\r\n/g, "\n").split("\n");
  const outputLines: string[] = [];
  let inFence = false;
  let pending: XmlBlockState | null = null;

  for (let i = 0; i < inputLines.length; i++) {
    const line = inputLines[i] ?? "";

    if (pending) {
      if (/^\s*```/.test(line)) {
        pending.inBodyFence = !pending.inBodyFence;
        pending.body.push(line);
        continue;
      }
      if (!pending.inBodyFence) {
        if (pending.useStandaloneClose) {
          const closeRe = new RegExp(`^[ \\t]*<\\/${pending.tag}\\s*>[ \\t]*$`, "i");
          if (closeRe.test(line)) {
            flushXmlBody(pending, outputLines);
            pending = null;
            continue;
          }
        } else {
          const inlineCloseRe = new RegExp(`^(.*?)<\\/${pending.tag}\\s*>`, "i");
          const mClose = line.match(inlineCloseRe);
          if (mClose) {
            const lead = mClose[1] ?? "";
            if (lead.length > 0) pending.body.push(lead);
            flushXmlBody(pending, outputLines);
            pending = null;
            continue;
          }
        }
      }
      pending.body.push(line);
      continue;
    }

    if (/^\s*```/.test(line)) {
      inFence = !inFence;
      outputLines.push(line);
      continue;
    }
    if (inFence) {
      outputLines.push(line);
      continue;
    }

    const mExecSingle = line.match(XML_EXEC_SINGLE_RE);
    if (mExecSingle) {
      const timeout = mExecSingle[1];
      const body = mExecSingle[2] ?? "";
      outputLines.push(timeout ? `EXECUTE(timeout=${timeout})` : "EXECUTE");
      outputLines.push("```python");
      outputLines.push(body);
      outputLines.push("```");
      continue;
    }

    const mWriteSingle = line.match(XML_WRITE_SINGLE_RE);
    if (mWriteSingle?.[1]) {
      const writePath = mWriteSingle[1];
      const body = mWriteSingle[2] ?? "";
      outputLines.push(`WRITE ${writePath}`);
      outputLines.push("```text");
      outputLines.push(body);
      outputLines.push("```");
      continue;
    }

    const mExecOpen = line.match(XML_EXEC_OPEN_RE);
    if (mExecOpen) {
      const timeout = mExecOpen[1];
      outputLines.push(timeout ? `EXECUTE(timeout=${timeout})` : "EXECUTE");
      pending = {
        tag: "EXECUTE",
        lang: "python",
        body: [],
        inBodyFence: false,
        useStandaloneClose: hasStandaloneClose(inputLines, i + 1, "EXECUTE"),
      };
      continue;
    }

    const mWriteOpen = line.match(XML_WRITE_OPEN_RE);
    if (mWriteOpen?.[1]) {
      outputLines.push(`WRITE ${mWriteOpen[1]}`);
      pending = {
        tag: "WRITE",
        lang: "text",
        body: [],
        inBodyFence: false,
        useStandaloneClose: hasStandaloneClose(inputLines, i + 1, "WRITE"),
      };
      continue;
    }

    let transformed = line;
    transformed = transformed.replace(XML_DELETE_RE, (_m, p: string) => `DELETE ${p.trim()}`);
    transformed = transformed.replace(XML_CD_RE, (_m, p: string) => `CD ${p.trim()}`);
    outputLines.push(transformed);
  }

  if (pending) {
    for (const b of pending.body) outputLines.push(b);
  }

  return outputLines.join("\n");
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
// Tool-call -> ParsedCommand mapping
//
// The model may reply with a fenced ```tool_calls JSON block instead of the
// native EXECUTE/WRITE/CD/DELETE syntax (see `shared/toolCalls.ts`). Each
// entry is mapped here onto the existing ParsedCommand shape so downstream
// dispatch needs no changes.

export type ToolCallMapError =
  | { type: "unrecognized-tool"; name: string }
  | { type: "missing-argument"; tool: string; argument: string };

interface LangToolSpec {
  lang: "python" | "bash" | "bun" | "node";
  argKeys: readonly string[];
}

const LANG_TOOLS: Record<string, LangToolSpec> = {
  bash: { lang: "bash", argKeys: ["command", "code", "script"] },
  shell: { lang: "bash", argKeys: ["command", "code", "script"] },
  execute: { lang: "bash", argKeys: ["command", "code", "script"] },
  exec: { lang: "bash", argKeys: ["command", "code", "script"] },
  run: { lang: "bash", argKeys: ["command", "code", "script"] },
  run_command: { lang: "bash", argKeys: ["command", "code", "script"] },
  shell_command: { lang: "bash", argKeys: ["command", "code", "script"] },
  python: { lang: "python", argKeys: ["code", "script", "command"] },
  py: { lang: "python", argKeys: ["code", "script", "command"] },
  python3: { lang: "python", argKeys: ["code", "script", "command"] },
  ailib: { lang: "python", argKeys: ["code", "script", "command"] },
  node: { lang: "node", argKeys: ["code", "script", "command"] },
  nodejs: { lang: "node", argKeys: ["code", "script", "command"] },
  bun: { lang: "bun", argKeys: ["code", "script", "command"] },
};

const WRITE_TOOLS = new Set(["write_file", "write", "create_file", "createfile", "save_file"]);
const DELETE_TOOLS = new Set([
  "delete_file",
  "delete",
  "deletefile",
  "rm",
  "remove_file",
  "unlink",
]);
const CD_TOOLS = new Set(["cd", "change_dir", "chdir"]);

const WRITE_PATH_KEYS = ["path", "file_path", "filepath", "file"] as const;
const WRITE_CONTENT_KEYS = ["content", "text", "data", "contents"] as const;
const DELETE_PATH_KEYS = WRITE_PATH_KEYS;
const CD_PATH_KEYS = ["path", "dir", "directory", "target"] as const;

function parseArgs(raw: string): Option<Record<string, unknown>> {
  try {
    const parsed: unknown = JSON.parse(raw);
    return isPlainRecord(parsed) ? Option_some(parsed) : Option_none;
  } catch {
    return Option_none;
  }
}

function isPlainRecord(value: unknown): value is Record<string, unknown> {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}

function pickString(
  args: Readonly<Record<string, unknown>>,
  keys: readonly string[],
): Option<string> {
  for (const key of keys) {
    const v = args[key];
    if (typeof v === "string" && v.length > 0) return Option_some(v);
  }
  return Option_none;
}

/**
 * Map a single OpenAI-style `ToolCall` to a `ParsedCommand`.
 *
 * Returns `Except_error` for unknown tools or missing required args; the
 * caller (`toolCallsToCommands`) drops those silently — matching the lenient
 * behaviour of the markdown parser.
 */
export function toolCallToCommand(call: ToolCall): Except<ToolCallMapError, ParsedCommand> {
  const rawName = call.function.name.trim();
  const name = rawName.toLowerCase();
  const argsOpt = parseArgs(call.function.arguments);
  if (Option_isNone(argsOpt)) {
    return Except_error({ type: "missing-argument", tool: rawName, argument: "arguments" });
  }
  const args = argsOpt.v;

  const langSpec = LANG_TOOLS[name];
  if (langSpec) {
    const code = pickString(args, langSpec.argKeys);
    if (Option_isNone(code)) {
      return Except_error({
        type: "missing-argument",
        tool: rawName,
        argument: langSpec.argKeys[0] ?? "code",
      });
    }
    const timeout = pickString(args, ["timeout"]);
    return Except_ok({
      lang: langSpec.lang,
      timeout: Option_isSome(timeout) ? timeout.v : DEFAULT_COMMAND_TIMEOUT,
      code: code.v,
      rawTrigger: "EXECUTE",
      path: "",
    });
  }

  if (WRITE_TOOLS.has(name)) {
    const path = pickString(args, WRITE_PATH_KEYS);
    const content = pickString(args, WRITE_CONTENT_KEYS);
    if (Option_isNone(path)) {
      return Except_error({ type: "missing-argument", tool: rawName, argument: "path" });
    }
    if (Option_isNone(content)) {
      return Except_error({ type: "missing-argument", tool: rawName, argument: "content" });
    }
    return Except_ok({
      lang: "write_file",
      timeout: "10s",
      code: content.v,
      rawTrigger: "WRITE",
      path: path.v,
    });
  }

  if (DELETE_TOOLS.has(name)) {
    const path = pickString(args, DELETE_PATH_KEYS);
    if (Option_isNone(path)) {
      return Except_error({ type: "missing-argument", tool: rawName, argument: "path" });
    }
    return Except_ok({
      lang: "delete_file",
      timeout: "10s",
      code: "",
      rawTrigger: "DELETE",
      path: path.v,
    });
  }

  if (CD_TOOLS.has(name)) {
    const path = pickString(args, CD_PATH_KEYS);
    if (Option_isNone(path)) {
      return Except_error({ type: "missing-argument", tool: rawName, argument: "path" });
    }
    return Except_ok({
      lang: "cd",
      timeout: "10s",
      code: path.v,
      rawTrigger: "CD",
      path: "",
    });
  }

  return Except_error({ type: "unrecognized-tool", name: rawName });
}

/**
 * Map a list of tool calls to `ParsedCommand`s, dropping any call that does
 * not map cleanly. Never throws.
 */
export function toolCallsToCommands(calls: readonly ToolCall[]): ParsedCommand[] {
  const commands: ParsedCommand[] = [];
  for (const call of calls) {
    const result = toolCallToCommand(call);
    if (Except_isOk(result)) commands.push(result.v);
  }
  return commands;
}

/** Extract `tool_calls` from a turn's chat text and map them to commands. */
export function parseToolCallCommandsFromTurn(turn: ExtractedTurn): ParsedCommand[] {
  const chat = turn.chatContent ?? "";
  if (!chat) return [];
  const parsed = parseToolCalls(chat);
  if (Option_isNone(parsed.toolCalls)) return [];
  return toolCallsToCommands(parsed.toolCalls.v);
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
