import { assertNever } from "../core/asserts";
import {
  type Except,
  Except_error,
  Except_isOk,
  Except_ok,
  type Option,
  Option_isSome,
  Option_none,
  Option_some,
} from "../core/types";
import { type ResponseToken, scanResponseTokens } from "./responseBlocks";
import { parseToolCallCommandsFromTurn, toolCallsToCommands } from "./toolCallMapper";
import { parseToolCalls } from "./toolCalls";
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

type Pending =
  | { t: "none" }
  | { t: "exec"; timeout: string }
  | { t: "write"; path: string };

interface CommandFoldState {
  commands: ParsedCommand[];
  pending: Pending;
  unterminatedFenceLang: Option<string>;
}

function foldToken(
  state: CommandFoldState,
  tok: ResponseToken,
  options?: CommandParseOptions,
): CommandFoldState {
  const commands = state.commands;

  switch (tok.t) {
    case "prose_line": {
      if (!tok.text.trim()) return state;
      return { ...state, pending: { t: "none" } };
    }

    case "directive": {
      const d = tok.directive;
      switch (d.t) {
        case "cd":
          return {
            ...state,
            pending: { t: "none" },
            commands: [
              ...commands,
              { lang: "cd", timeout: "10s", code: d.path, rawTrigger: "CD", path: "" },
            ],
          };
        case "delete":
          return {
            ...state,
            pending: { t: "none" },
            commands: [
              ...commands,
              {
                lang: "delete_file",
                timeout: "10s",
                code: "",
                rawTrigger: "DELETE",
                path: d.path,
              },
            ],
          };
        case "write":
          return { ...state, pending: { t: "write", path: d.path } };
        case "execute":
          return { ...state, pending: { t: "exec", timeout: d.timeout } };
        case "ignore_prev":
          if (state.pending.t === "write") {
            return { ...state, pending: { t: "none" } };
          }
          if (commands.length > 0) {
            return { ...state, commands: commands.slice(0, -1) };
          }
          return state;
        default:
          return assertNever(d);
      }
    }

    case "code_block": {
      if (!tok.closed) {
        return {
          ...state,
          pending: { t: "none" },
          unterminatedFenceLang: Option_some(tok.language),
        };
      }
      const code = tok.code.trim();
      if (state.pending.t === "write") {
        return {
          ...state,
          pending: { t: "none" },
          commands: [
            ...commands,
            {
              lang: "write_file",
              timeout: "10s",
              code,
              rawTrigger: "WRITE",
              path: state.pending.path,
            },
          ],
        };
      }
      if (state.pending.t === "exec") {
        if (code) {
          const lang = resolveExecLang(tok.language, options);
          if (lang) {
            return {
              ...state,
              pending: { t: "none" },
              commands: [
                ...commands,
                {
                  lang,
                  timeout: state.pending.timeout,
                  code,
                  rawTrigger: "EXECUTE",
                  path: "",
                },
              ],
            };
          }
        }
        return { ...state, pending: { t: "none" } };
      }
      return state;
    }

    case "xml_command": {
      if (tok.kind === "write") {
        return {
          ...state,
          pending: { t: "none" },
          commands: [
            ...commands,
            {
              lang: "write_file",
              timeout: "10s",
              code: tok.code,
              rawTrigger: "WRITE",
              path: tok.path,
            },
          ],
        };
      }
      if (tok.code) {
        const lang = resolveExecLang(tok.language, options);
        if (lang) {
          return {
            ...state,
            pending: { t: "none" },
            commands: [
              ...commands,
              {
                lang,
                timeout: tok.timeout,
                code: tok.code,
                rawTrigger: "EXECUTE",
                path: "",
              },
            ],
          };
        }
      }
      return { ...state, pending: { t: "none" } };
    }

    default:
      return assertNever(tok);
  }
}

export function parseCommandsFromTokens(
  tokens: readonly ResponseToken[],
  options?: CommandParseOptions,
): Except<CommandParseError, ParsedCommand[]> {
  let state: CommandFoldState = {
    commands: [],
    pending: { t: "none" },
    unterminatedFenceLang: Option_none,
  };
  for (const tok of tokens) {
    state = foldToken(state, tok, options);
  }
  if (Option_isSome(state.unterminatedFenceLang)) {
    return Except_error({
      type: "unterminated-fence",
      fenceLang: state.unterminatedFenceLang.v,
      partialCommands: state.commands,
    });
  }
  return Except_ok(state.commands);
}

export function parseCommands(
  text: string,
  options?: CommandParseOptions,
): Except<CommandParseError, ParsedCommand[]> {
  if (!text || text.trim().length === 0) {
    return Except_error({ type: "empty-input" });
  }
  return parseCommandsFromTokens(scanResponseTokens(text), options);
}

function collectCommands(r: Except<CommandParseError, ParsedCommand[]>): ParsedCommand[] {
  if (Except_isOk(r)) return r.v;
  if (r.error.type === "unterminated-fence") return r.error.partialCommands;
  return [];
}

function parseCommandsFromTurnMarkdown(
  turn: ExtractedTurn,
  tokens: readonly ResponseToken[],
  options?: CommandParseOptions,
): Except<CommandParseError, ParsedCommand[]> {
  const direct =
    tokens.length > 0
      ? parseCommandsFromTokens(tokens, options)
      : Except_error<CommandParseError, ParsedCommand[]>({ type: "empty-input" });

  if (collectCommands(direct).length > 0) return direct;

  if (turn.codeBlocks.length > 0) {
    const execTriggers: string[] = [];
    for (const tok of tokens) {
      if (tok.t === "directive" && tok.directive.t === "execute") {
        execTriggers.push(tok.directive.timeout || DEFAULT_COMMAND_TIMEOUT);
      }
    }
    if (execTriggers.length > 0 && execTriggers.length === turn.codeBlocks.length) {
      const paired: ParsedCommand[] = [];
      for (let k = 0; k < execTriggers.length; k += 1) {
        const timeout = execTriggers[k];
        const cb = turn.codeBlocks[k];
        if (!timeout || !cb) continue;
        const code = cleanExtractedCode(cb.code);
        const lang = resolveExecLang(cb.language, options);
        if (code && lang) {
          paired.push({ lang, timeout, code, rawTrigger: "EXECUTE", path: "" });
        }
      }
      if (paired.length > 0) return Except_ok(paired);
    }

    const syntheticTokens: ResponseToken[] = turn.codeBlocks.map((cb, idx) => ({
      t: "code_block",
      id: `syn_${idx}`,
      source: "fenced",
      language: cb.language.trim().toLowerCase(),
      code: cleanExtractedCode(cb.code),
      closed: true,
      raw: cb.code,
      detectedPath: null,
    }));
    return parseCommandsFromTokens([...tokens, ...syntheticTokens], options);
  }

  return direct;
}

export interface TurnScriptBlock {
  readonly language: string;
  readonly code: string;
  readonly commands: ParsedCommand[];
}

/**
 * Extract executable commands from a standalone code block (language script or tool_calls).
 */
export function extractBlockCommands(
  language: string,
  code: string,
  options?: CommandParseOptions,
): ParsedCommand[] {
  const trimmed = code.trim();
  if (!trimmed) return [];
  const norm = language.trim().toLowerCase();

  if (norm === "tool_calls" || norm === "tool_call" || norm === "toolcalls") {
    const parsed = parseToolCalls(trimmed);
    return Option_isSome(parsed.toolCalls) ? toolCallsToCommands(parsed.toolCalls.v) : [];
  }

  const execLang =
    normalizeSupportedLanguage(language) ??
    (!norm && options?.allowEmptyLangExecute !== false
      ? (options?.defaultEmptyLang ?? DEFAULT_EMPTY_LANG_EXECUTE)
      : null);
  if (execLang) {
    return [
      {
        lang: execLang,
        timeout: DEFAULT_COMMAND_TIMEOUT,
        code: trimmed,
        rawTrigger: "EXECUTE",
        path: "",
      },
    ];
  }

  if (norm === "json" || norm === "") {
    const parsed = parseToolCalls(trimmed);
    return Option_isSome(parsed.toolCalls) ? toolCallsToCommands(parsed.toolCalls.v) : [];
  }

  return [];
}

export interface TurnCommandSummary {
  readonly explicitResult: Except<CommandParseError, ParsedCommand[]>;
  readonly scriptBlocks: readonly TurnScriptBlock[];
  readonly manualCommands: ParsedCommand[];
  readonly autoExecResult: Except<CommandParseError, ParsedCommand[]>;
}

export function extractTurnScriptBlocksFromTokens(
  turn: ExtractedTurn,
  tokens: readonly ResponseToken[],
  options?: CommandParseOptions,
): TurnScriptBlock[] {
  const chat = turn.chatContent ?? "";
  const tokenBlocks = tokens.flatMap((tok) =>
    tok.t === "code_block" && tok.closed && tok.code.trim().length > 0
      ? [{ language: tok.language, code: tok.code.trim() }]
      : [],
  );
  const extraBlocks =
    turn.codeBlocks.length > 0 && !chat.includes("```")
      ? turn.codeBlocks.flatMap((cb) => {
          const cleaned = cleanExtractedCode(cb.code);
          return cleaned && !chat.includes(cleaned)
            ? [{ language: cb.language, code: cleaned }]
            : [];
        })
      : [];

  return [...tokenBlocks, ...extraBlocks].flatMap((block) => {
    const commands = extractBlockCommands(block.language, block.code, options);
    return commands.length > 0
      ? [{ language: block.language, code: block.code, commands }]
      : [];
  });
}

export function extractTurnScriptBlocks(
  turn: ExtractedTurn,
  options?: CommandParseOptions,
): TurnScriptBlock[] {
  const chat = turn.chatContent ?? "";
  const tokens = chat.trim().length > 0 ? scanResponseTokens(chat) : [];
  return extractTurnScriptBlocksFromTokens(turn, tokens, options);
}

function parseExplicitCommandsFromTurnTokens(
  turn: ExtractedTurn,
  tokens: readonly ResponseToken[],
  options?: CommandParseOptions,
): Except<CommandParseError, ParsedCommand[]> {
  const markdownResult = parseCommandsFromTurnMarkdown(turn, tokens, options);
  if (collectCommands(markdownResult).length > 0) return markdownResult;

  const toolCallCommands = parseToolCallCommandsFromTurn(turn, tokens);
  if (toolCallCommands.length > 0) return Except_ok(toolCallCommands);

  return markdownResult;
}

/**
 * Single-pass command summary over pre-scanned `ResponseToken[]`:
 * computes explicit commands, runnable script blocks, manual fallback commands,
 * and the strict auto-exec decision without re-scanning the turn text.
 */
export function summarizeTurnCommandsFromTokens(
  turn: ExtractedTurn,
  tokens: readonly ResponseToken[],
  options?: CommandParseOptions,
): TurnCommandSummary {
  const explicitResult = parseExplicitCommandsFromTurnTokens(turn, tokens, options);
  const explicitCmds = collectCommands(explicitResult);
  const scriptBlocks = extractTurnScriptBlocksFromTokens(turn, tokens, options);
  const manualCommands =
    explicitCmds.length > 0
      ? explicitCmds
      : scriptBlocks.flatMap((b) => b.commands);

  let autoExecResult = explicitResult;
  if (explicitCmds.length === 0 && scriptBlocks.length === 1) {
    const only = scriptBlocks[0];
    if (
      only &&
      normalizeSupportedLanguage(only.language) === "python" &&
      /\bailib\b/.test(only.code)
    ) {
      autoExecResult = Except_ok(only.commands);
    }
  }

  return { explicitResult, scriptBlocks, manualCommands, autoExecResult };
}

export function summarizeTurnCommands(
  turn: ExtractedTurn,
  options?: CommandParseOptions,
): TurnCommandSummary {
  const chat = turn.chatContent ?? "";
  const tokens = chat.trim().length > 0 ? scanResponseTokens(chat) : [];
  return summarizeTurnCommandsFromTokens(turn, tokens, options);
}

/**
 * Parse the commands the model asked us to run in a single scanned pass.
 */
export function parseCommandsFromTurn(
  turn: ExtractedTurn,
  options?: CommandParseOptions,
): Except<CommandParseError, ParsedCommand[]> {
  const chat = turn.chatContent ?? "";
  const tokens = chat.trim().length > 0 ? scanResponseTokens(chat) : [];
  return parseExplicitCommandsFromTurnTokens(turn, tokens, options);
}

/**
 * Commands used by manual `Run N Cmd(s)` when user runs the whole turn:
 * explicit EXECUTE/tool_calls commands if present, otherwise all runnable script blocks.
 */
export function resolveTurnManualCommands(
  turn: ExtractedTurn,
  options?: CommandParseOptions,
): ParsedCommand[] {
  return summarizeTurnCommands(turn, options).manualCommands;
}

/**
 * Auto-execute command resolver:
 * - Runs explicit EXECUTE/WRITE/CD/DELETE/tool_calls commands if present.
 * - Otherwise auto-runs ONLY when there is a single runnable script block in the turn
 *   whose language is explicitly `python` and whose code references `ailib`.
 */
export function parseAutoExecCommandsFromTurn(
  turn: ExtractedTurn,
  options?: CommandParseOptions,
): Except<CommandParseError, ParsedCommand[]> {
  return summarizeTurnCommands(turn, options).autoExecResult;
}

export function hasExecutableCommands(text: string, options?: CommandParseOptions): boolean {
  const result = parseCommands(text, options);
  if (result.t === "ok") return result.v.length > 0;
  return result.error.type === "unterminated-fence" && result.error.partialCommands.length > 0;
}
