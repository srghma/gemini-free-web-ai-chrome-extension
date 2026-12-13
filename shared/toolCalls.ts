/**
 * Emulated tool calling for web-chat models (Gemini, DeepSeek, ...).
 *
 * The model is instructed to reply with a fenced ```tool_calls JSON block:
 *
 * ```tool_calls
 * [{"name": "bash", "arguments": {"command": "ls"}}]
 * ```
 *
 * "Did the reply contain any calls?" is modelled as `Option<readonly ToolCall[]>`
 * (see PLAN.md "No exceptions for control flow"). Individual calls that
 * fail to parse are dropped; nothing here throws.
 *
 * Mapping parsed `ToolCall`s onto `ParsedCommand`s lives in `commandParser.ts`
 * (`toolCallToCommand`) — this module is protocol-agnostic.
 */

import {
  Option_isNone,
  Option_isSome,
  Option_none,
  type Option,
  Option_some,
} from "../core/types";

export interface ToolCallFunction {
  name: string;
  arguments: string;
}

export interface ToolCall {
  id: string;
  type: "function";
  function: ToolCallFunction;
}

export interface ParsedToolCalls {
  /** Text with the tool-call block removed (leading/trailing whitespace trimmed). */
  content: string;
  /** `Option_none` when the reply contains no tool-call block. */
  toolCalls: Option<readonly ToolCall[]>;
}

export interface NormalizedToolSpec {
  name: string;
  description: string;
  parameters: unknown;
}

// ---------------------------------------------------------------------------
// Wire-format regexes

const FENCE_RE = /```[a-zA-Z_]*\s*\n?([\s\S]*?)```/g;
const XML_BLOCK_RE = /<(tool_calls?|function_calls?)\b[^>]*>([\s\S]*?)<\/\1>/gi;
const FUNC_TAG_RE =
  /<\s*(?:function|tool)\b[^>]*\bname\s*=\s*["']([^"']+)["'][^>]*>([\s\S]*?)<\s*\/\s*(?:function|tool)\s*>/gi;
const PARAM_TAG_RE =
  /<\s*parameter\b[^>]*\bname\s*=\s*["']([^"']+)["'][^>]*>([\s\S]*?)<\s*\/\s*parameter\s*>/gi;
const DSML_SEP_RE = /function\s*<\|tool[_\u2581]?sep\|>\s*([A-Za-z_][\w\-.]*)/i;
const DSML_TOKEN_RE = /<\|[^|]*\|>/g;

// ---------------------------------------------------------------------------
// Low-level helpers

let callCounter = 0;

function nextCallId(): string {
  callCounter += 1;
  return `call_${Date.now().toString(36)}_${callCounter.toString(36)}`;
}

function isRecord(value: unknown): value is Record<string, unknown> {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}

function nonEmptyString(value: unknown): Option<string> {
  return typeof value === "string" && value.length > 0 ? Option_some(value) : Option_none;
}

function firstSome(opts: readonly Option<string>[]): Option<string> {
  for (const o of opts) {
    if (Option_isSome(o)) return o;
  }
  return Option_none;
}

function execAll(re: RegExp, text: string): RegExpExecArray[] {
  const flags = re.flags.includes("g") ? re.flags : `${re.flags}g`;
  const scanner = new RegExp(re.source, flags);
  const matches: RegExpExecArray[] = [];
  let match: RegExpExecArray | null = scanner.exec(text);
  while (match !== null) {
    matches.push(match);
    if (match.index === scanner.lastIndex) scanner.lastIndex += 1;
    match = scanner.exec(text);
  }
  return matches;
}

/** Index of the closing bracket matching the opener at `start`, or `Option_none`. */
function matchBracket(text: string, start: number): Option<number> {
  const opener = text.charAt(start);
  let closer = "";
  if (opener === "{") closer = "}";
  else if (opener === "[") closer = "]";
  else if (opener === "(") closer = ")";
  if (!closer) return Option_none;

  let depth = 0;
  let quote: string | null = null;
  let escaped = false;
  for (let i = start; i < text.length; i += 1) {
    const ch = text.charAt(i);
    if (quote !== null) {
      if (escaped) escaped = false;
      else if (ch === "\\") escaped = true;
      else if (ch === quote) quote = null;
      continue;
    }
    if (ch === '"' || ch === "'") {
      quote = ch;
      continue;
    }
    if (ch === opener) depth += 1;
    else if (ch === closer) {
      depth -= 1;
      if (depth === 0) return Option_some(i);
    }
  }
  return Option_none;
}

function jsonBlocks(text: string): string[] {
  const blocks: string[] = [];
  for (let i = 0; i < text.length; i += 1) {
    const ch = text.charAt(i);
    if (ch === "{" || ch === "[") {
      const end = matchBracket(text, i);
      if (Option_isSome(end)) {
        blocks.push(text.slice(i, end.v + 1));
        i = end.v;
      }
    }
  }
  return blocks;
}

function firstJson(text: string): Option<unknown> {
  for (const block of jsonBlocks(text)) {
    try {
      return Option_some(JSON.parse(block) as unknown);
    } catch {
      // keep looking
    }
  }
  return Option_none;
}

// ---------------------------------------------------------------------------
// ToolCall construction

function callFromItem(item: unknown, allowed: ReadonlySet<string>): Option<ToolCall> {
  if (!isRecord(item)) return Option_none;
  const fnCandidate = item["function"] ?? item["function_call"];
  const fn: Record<string, unknown> = isRecord(fnCandidate) ? fnCandidate : {};

  const name = firstSome([
    nonEmptyString(item["name"]),
    nonEmptyString(item["tool"]),
    nonEmptyString(item["tool_name"]),
    nonEmptyString(item["recipient_name"]),
    nonEmptyString(fn["name"]),
  ]);
  if (Option_isNone(name)) return Option_none;
  if (allowed.size > 0 && !allowed.has(name.v)) return Option_none;

  let args: unknown = item["arguments"];
  if (args === undefined) args = fn["arguments"];
  if (args === undefined) args = item["parameters"];
  if (args === undefined) args = item["args"];
  if (args === undefined) args = item["input"];

  const argsString = typeof args === "string" ? args : JSON.stringify(args ?? {});
  const rawId = nonEmptyString(item["id"]);
  const id = Option_isSome(rawId) ? rawId.v : nextCallId();

  return Option_some({
    id,
    type: "function",
    function: { name: name.v, arguments: argsString },
  });
}

function callsFromData(data: unknown, allowed: ReadonlySet<string>): Option<readonly ToolCall[]> {
  let items: readonly unknown[];
  if (isRecord(data)) {
    const container =
      data["tool_calls"] ?? data["tool_call"] ?? data["function_call"] ?? data["calls"];
    if (Array.isArray(container)) items = container;
    else if (isRecord(container)) items = [container];
    else items = [data];
  } else if (Array.isArray(data)) {
    items = data;
  } else {
    return Option_none;
  }

  const calls: ToolCall[] = [];
  for (const item of items) {
    const call = callFromItem(item, allowed);
    if (Option_isSome(call)) calls.push(call.v);
  }
  return calls.length > 0 ? Option_some(calls) : Option_none;
}

function coerceCalls(raw: string, allowed: ReadonlySet<string>): Option<readonly ToolCall[]> {
  const trimmed = raw.trim();
  if (!trimmed) return Option_none;

  const candidates: string[] = [trimmed];
  for (const block of jsonBlocks(trimmed)) {
    if (!candidates.includes(block)) candidates.push(block);
  }
  for (const candidate of candidates) {
    try {
      const parsed: unknown = JSON.parse(candidate);
      const calls = callsFromData(parsed, allowed);
      if (Option_isSome(calls)) return calls;
    } catch {
      // try next candidate
    }
  }
  return Option_none;
}

// ---------------------------------------------------------------------------
// Per-format parsers

function parseXmlCalls(inner: string, allowed: ReadonlySet<string>): Option<readonly ToolCall[]> {
  const calls: ToolCall[] = [];
  for (const match of execAll(FUNC_TAG_RE, inner)) {
    const name = match[1] ?? "";
    const body = match[2] ?? "";
    const params: Record<string, string> = {};
    for (const param of execAll(PARAM_TAG_RE, body)) {
      params[param[1] ?? ""] = (param[2] ?? "").trim();
    }
    let args: unknown = params;
    if (Object.keys(params).length === 0) {
      const json = firstJson(body);
      args = Option_isSome(json) ? json.v : {};
    }
    const call = callFromItem({ name, arguments: args }, allowed);
    if (Option_isSome(call)) calls.push(call.v);
  }
  if (calls.length > 0) return Option_some(calls);
  return coerceCalls(inner, allowed);
}

interface DsmlResult {
  calls: ToolCall[];
  start: number;
  end: number;
}

function parseDsml(text: string, allowed: ReadonlySet<string>): Option<DsmlResult> {
  const match = DSML_SEP_RE.exec(text);
  if (!match) return Option_none;
  const name = match[1] ?? "";
  let args: unknown = {};
  let end = match.index + match[0].length;

  let brace = -1;
  for (let i = end; i < text.length; i += 1) {
    const ch = text.charAt(i);
    if (ch === "{" || ch === "[") {
      brace = i;
      break;
    }
  }
  if (brace >= 0) {
    const close = matchBracket(text, brace);
    if (Option_isSome(close)) {
      try {
        args = JSON.parse(text.slice(brace, close.v + 1)) as unknown;
        end = close.v + 1;
      } catch {
        // leave args as {}
      }
    }
  }
  const call = callFromItem({ name, arguments: args }, allowed);
  return Option_isSome(call)
    ? Option_some({ calls: [call.v], start: match.index, end })
    : Option_none;
}

function removeOnce(haystack: string, needle: string): string {
  const index = haystack.indexOf(needle);
  if (index < 0) return haystack;
  return haystack.slice(0, index) + haystack.slice(index + needle.length);
}

// ---------------------------------------------------------------------------
// Public API

/**
 * Split a model reply into visible prose and OpenAI-style `tool_calls`.
 *
 * Precedence: fenced block (last first — reasoning usually precedes the
 * actual call), then XML/DSML tags, then any balanced JSON block in prose,
 * then the whole reply as JSON.
 */
export function parseToolCalls(text: string, allowedNames?: Iterable<string>): ParsedToolCalls {
  if (!text) return { content: text, toolCalls: Option_none };
  const allowed: ReadonlySet<string> = new Set(allowedNames ?? []);

  // 1. Fenced blocks, last first.
  const fences: Array<{ raw: string; body: string }> = [];
  for (const match of execAll(FENCE_RE, text)) {
    fences.push({ raw: match[0], body: match[1] ?? "" });
  }
  for (let i = fences.length - 1; i >= 0; i -= 1) {
    const fence = fences[i];
    if (!fence) continue;
    const calls = coerceCalls(fence.body, allowed);
    if (Option_isSome(calls)) {
      return { content: removeOnce(text, fence.raw).trim(), toolCalls: calls };
    }
  }

  // 2. Native XML / DSML markup.
  for (const match of execAll(XML_BLOCK_RE, text)) {
    const calls = parseXmlCalls(match[2] ?? "", allowed);
    if (Option_isSome(calls)) {
      return { content: removeOnce(text, match[0]).trim(), toolCalls: calls };
    }
  }
  const dsml = parseDsml(text, allowed);
  if (Option_isSome(dsml)) {
    const cleaned = (text.slice(0, dsml.v.start) + text.slice(dsml.v.end)).replace(
      DSML_TOKEN_RE,
      "",
    );
    return { content: cleaned.trim(), toolCalls: Option_some(dsml.v.calls) };
  }

  // 3. Any balanced JSON block embedded in prose.
  for (const block of jsonBlocks(text)) {
    const calls = coerceCalls(block, allowed);
    if (Option_isSome(calls)) {
      return { content: removeOnce(text, block).trim(), toolCalls: calls };
    }
  }

  // 4. The whole reply is JSON.
  const whole = coerceCalls(text, allowed);
  if (Option_isSome(whole)) return { content: "", toolCalls: whole };

  return { content: text, toolCalls: Option_none };
}

export function hasToolCalls(parsed: ParsedToolCalls): boolean {
  return Option_isSome(parsed.toolCalls) && parsed.toolCalls.v.length > 0;
}

// ---------------------------------------------------------------------------
// Instruction builder (see https://github.com/Tsuev/opencode-deepseek)

export function normalizeToolSpecs(tools: unknown): NormalizedToolSpec[] {
  if (!Array.isArray(tools)) return [];
  const specs: NormalizedToolSpec[] = [];
  for (const tool of tools) {
    if (!isRecord(tool)) continue;
    const fn: Record<string, unknown> = isRecord(tool["function"]) ? tool["function"] : tool;
    const name = nonEmptyString(fn["name"]);
    if (Option_isNone(name)) continue;
    const description = nonEmptyString(fn["description"]);
    specs.push({
      name: name.v,
      description: Option_isSome(description) ? description.v : "",
      parameters: fn["parameters"] ?? { type: "object", properties: {} },
    });
  }
  return specs;
}

function forcedToolName(toolChoice: unknown): Option<string> {
  if (isRecord(toolChoice)) {
    const fn = toolChoice["function"];
    if (isRecord(fn)) {
      const name = nonEmptyString(fn["name"]);
      if (Option_isSome(name)) return name;
    }
  }
  return Option_none;
}

export function buildToolInstructions(tools: unknown, toolChoice?: unknown): string {
  const specs = normalizeToolSpecs(tools);
  if (specs.length === 0) return "";

  const rendered = specs.map((spec) => JSON.stringify(spec)).join("\n");
  const example = specs[0]?.name ?? "tool_name";

  let out =
    "You can call functions (tools). Available tools, given as JSON Schema:\n\n" +
    rendered +
    "\n\nTo call one or more tools, your ENTIRE reply must be a single fenced code block in exactly this format and nothing else:\n\n" +
    "```tool_calls\n" +
    '[{"name": "", "arguments": {}}]\n' +
    "```\n\n" +
    "Hard rules:\n" +
    "- The fenced `tool_calls` block must be the WHOLE reply. Never write any text, plan, explanation, or reasoning before or after it.\n" +
    "- Never describe the action you are about to take — perform it by emitting the block.\n" +
    "- Use the exact tool name and an `arguments` object matching that tool's schema. To call several tools, put multiple objects in the array.\n" +
    "- Never use XML/DSML tags.\n" +
    "- Only if no tool is needed, answer normally in plain text and do NOT emit a tool_calls block.\n\n" +
    `Example — to use the \`${example}\` tool, reply with exactly:\n\n` +
    "```tool_calls\n" +
    `[{"name": "${example}", "arguments": {}}]\n` +
    "```";

  const forced = forcedToolName(toolChoice);
  if (Option_isSome(forced)) {
    out += `\n\nYou MUST call the tool \`${forced.v}\` now. Reply with ONLY the fenced tool_calls block.`;
  } else if (toolChoice === "required") {
    out += "\n\nYou MUST call one of the tools now. Reply with ONLY the fenced tool_calls block.";
  } else if (toolChoice === "none") {
    out += "\n\nDo NOT call any tools; answer in plain text.";
  }

  if (toolChoice !== "none") {
    out +=
      "\n\nREMINDER: if you are about to perform any action, respond with the fenced ```tool_calls block now, as your entire reply — no other text.";
  }
  return out;
}
