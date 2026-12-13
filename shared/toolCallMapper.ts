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
import type { ResponseToken } from "./responseBlocks";
import { type ToolCall, parseToolCalls, parseToolCallsFromTokens } from "./toolCalls";
import type { ExtractedTurn, ParsedCommand } from "./types";

const DEFAULT_COMMAND_TIMEOUT = "1h";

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
  run_shell_command: { lang: "bash", argKeys: ["command", "code", "script"] },
  execute_command: { lang: "bash", argKeys: ["command", "code", "script"] },
  local_shell: { lang: "bash", argKeys: ["command", "code", "script"] },
  terminal: { lang: "bash", argKeys: ["command", "code", "script"] },
  sh: { lang: "bash", argKeys: ["command", "code", "script"] },
  zsh: { lang: "bash", argKeys: ["command", "code", "script"] },
  run_bash: { lang: "bash", argKeys: ["command", "code", "script"] },
  python: { lang: "python", argKeys: ["code", "script", "command"] },
  py: { lang: "python", argKeys: ["code", "script", "command"] },
  python3: { lang: "python", argKeys: ["code", "script", "command"] },
  run_python: { lang: "python", argKeys: ["code", "script", "command"] },
  ailib: { lang: "python", argKeys: ["code", "script", "command"] },
  node: { lang: "node", argKeys: ["code", "script", "command"] },
  nodejs: { lang: "node", argKeys: ["code", "script", "command"] },
  bun: { lang: "bun", argKeys: ["code", "script", "command"] },
};

const WRITE_TOOLS = new Set([
  "write_file",
  "write",
  "create_file",
  "createfile",
  "save_file",
  "write_to_file",
  "overwrite_file",
  "put_file",
  "file_write",
]);
const DELETE_TOOLS = new Set([
  "delete_file",
  "delete",
  "deletefile",
  "rm",
  "remove_file",
  "unlink",
]);
const CD_TOOLS = new Set(["cd", "change_dir", "chdir"]);
const READ_TOOLS = new Set(["read_file", "read", "view_file", "cat"]);
const EDIT_TOOLS = new Set(["edit_file", "str_replace", "replace", "replace_in_file"]);
const LIST_TOOLS = new Set(["list_dir", "list_directory", "ls", "dir"]);
const GREP_TOOLS = new Set(["grep", "grep_search", "search_files"]);
const GLOB_TOOLS = new Set(["glob", "find_files"]);
const PWD_TOOLS = new Set(["pwd"]);

const PATH_KEYS = ["path", "file_path", "filepath", "file", "target_file"] as const;
const WRITE_CONTENT_KEYS = ["content", "text", "data", "contents"] as const;
const CD_PATH_KEYS = ["path", "dir", "directory", "target"] as const;
const LIST_PATH_KEYS = [
  "path",
  "dir_path",
  "directory",
  "dir",
  "target",
  "target_directory",
] as const;
const EDIT_OLD_KEYS = [
  "old_string",
  "old_str",
  "old_text",
  "old",
  "search",
  "target_content",
  "TargetContent",
] as const;
const EDIT_NEW_KEYS = [
  "new_string",
  "new_str",
  "new_text",
  "new",
  "replace",
  "replacement_content",
  "ReplacementContent",
] as const;
const PATTERN_KEYS = ["pattern", "query", "regex", "glob", "text"] as const;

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
  allowEmpty = false,
): Option<string> {
  for (const key of keys) {
    const v = args[key];
    if (typeof v === "string" && (allowEmpty || v.length > 0)) return Option_some(v);
  }
  return Option_none;
}

function pyJsonCmd(payload: unknown, body: string): ParsedCommand {
  const code = `import json\n_p = json.loads(${JSON.stringify(JSON.stringify(payload))})\n${body}`;
  return {
    lang: "python",
    timeout: DEFAULT_COMMAND_TIMEOUT,
    code,
    rawTrigger: "EXECUTE",
    path: "",
  };
}

/**
 * Map a single normalized `ToolCall` (OpenAI, Anthropic, Gemini, ```tool_calls)
 * to a `ParsedCommand`.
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
    const path = pickString(args, PATH_KEYS);
    const content = pickString(args, WRITE_CONTENT_KEYS, true);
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
    const path = pickString(args, PATH_KEYS);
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

  if (READ_TOOLS.has(name)) {
    const path = pickString(args, PATH_KEYS);
    if (Option_isNone(path)) {
      return Except_error({ type: "missing-argument", tool: rawName, argument: "path" });
    }
    const payload = {
      path: path.v,
      offset: args["offset"] ?? args["start_line"] ?? null,
      limit: args["limit"] ?? null,
      end_line: args["end_line"] ?? null,
    };
    return Except_ok(
      pyJsonCmd(
        payload,
        [
          'with open(_p["path"], "r", encoding="utf-8", errors="replace") as _f:',
          "    _lines = _f.readlines()",
          '_off = max(1, int(_p["offset"])) if _p.get("offset") is not None else 1',
          '_lim = int(_p["limit"]) if _p.get("limit") is not None else None',
          '_end = (_off - 1 + _lim) if _lim is not None else (int(_p["end_line"]) if _p.get("end_line") is not None else len(_lines))',
          'sys.stdout.write("".join(_lines[_off - 1 : _end]))',
        ].join("\n"),
      ),
    );
  }

  if (EDIT_TOOLS.has(name)) {
    const path = pickString(args, PATH_KEYS);
    const oldText = pickString(args, EDIT_OLD_KEYS);
    const newText = pickString(args, EDIT_NEW_KEYS, true);
    if (Option_isNone(path)) {
      return Except_error({ type: "missing-argument", tool: rawName, argument: "path" });
    }
    if (Option_isNone(oldText)) {
      return Except_error({ type: "missing-argument", tool: rawName, argument: "old_string" });
    }
    if (Option_isNone(newText)) {
      return Except_error({ type: "missing-argument", tool: rawName, argument: "new_string" });
    }
    const payload = {
      path: path.v,
      old: oldText.v,
      new: newText.v,
      replace_all: Boolean(args["replace_all"]),
    };
    return Except_ok(
      pyJsonCmd(
        payload,
        [
          '_txt = Path(_p["path"]).read_text(encoding="utf-8")',
          '_cnt = _txt.count(_p["old"])',
          "if _cnt == 0:",
          "    raise SystemExit(f\"edit_file: old_string not found in {_p['path']}\")",
          'if _cnt > 1 and not _p.get("replace_all"):',
          "    raise SystemExit(f\"edit_file: old_string matched {_cnt} times in {_p['path']}\")",
          '_updated = _txt.replace(_p["old"], _p["new"]) if _p.get("replace_all") else _txt.replace(_p["old"], _p["new"], 1)',
          'Path(_p["path"]).write_text(_updated, encoding="utf-8")',
          "print(f\"Updated {_p['path']}\")",
        ].join("\n"),
      ),
    );
  }

  if (LIST_TOOLS.has(name)) {
    const path = pickString(args, LIST_PATH_KEYS);
    const target = Option_isSome(path) ? path.v : ".";
    return Except_ok(
      pyJsonCmd(
        { path: target },
        [
          'for _e in sorted(Path(_p["path"]).iterdir(), key=lambda x: x.name):',
          '    print(f"{_e.name}/" if _e.is_dir() else _e.name)',
        ].join("\n"),
      ),
    );
  }

  if (GREP_TOOLS.has(name)) {
    const pattern = pickString(args, PATTERN_KEYS);
    if (Option_isNone(pattern)) {
      return Except_error({ type: "missing-argument", tool: rawName, argument: "pattern" });
    }
    const path = pickString(args, LIST_PATH_KEYS);
    const target = Option_isSome(path) ? path.v : ".";
    return Except_ok(
      pyJsonCmd(
        { pattern: pattern.v, path: target },
        [
          "import shutil, subprocess",
          'if shutil.which("rg"):',
          '    _rc = subprocess.run(["rg", "-n", "--no-heading", _p["pattern"], _p["path"]]).returncode',
          "    if _rc not in (0, 1): raise SystemExit(_rc)",
          "else:",
          "    import re",
          '    _rx = re.compile(_p["pattern"])',
          '    for _f in sorted(Path(_p["path"]).rglob("*")):',
          "        if _f.is_file():",
          '            for _i, _l in enumerate(_f.read_text(errors="replace").splitlines(), 1):',
          '                if _rx.search(_l): print(f"{_f}:{_i}:{_l}")',
        ].join("\n"),
      ),
    );
  }

  if (GLOB_TOOLS.has(name)) {
    const pattern = pickString(args, PATTERN_KEYS);
    if (Option_isNone(pattern)) {
      return Except_error({ type: "missing-argument", tool: rawName, argument: "pattern" });
    }
    const path = pickString(args, LIST_PATH_KEYS);
    const target = Option_isSome(path) ? path.v : ".";
    return Except_ok(
      pyJsonCmd(
        { pattern: pattern.v, path: target },
        'for _m in sorted(Path(_p["path"]).glob(_p["pattern"])): print(_m)',
      ),
    );
  }

  if (PWD_TOOLS.has(name)) {
    return Except_ok({
      lang: "python",
      timeout: DEFAULT_COMMAND_TIMEOUT,
      code: "print(os.getcwd())",
      rawTrigger: "EXECUTE",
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

/** Extract tool calls from a turn's chat text and map them to commands. */
export function parseToolCallCommandsFromTurn(
  turn: ExtractedTurn,
  preScannedTokens?: readonly ResponseToken[],
): ParsedCommand[] {
  const chat = turn.chatContent ?? "";
  if (!chat) return [];
  const parsed = preScannedTokens
    ? parseToolCallsFromTokens(chat, preScannedTokens)
    : parseToolCalls(chat);
  if (Option_isNone(parsed.toolCalls)) return [];
  return toolCallsToCommands(parsed.toolCalls.v);
}
