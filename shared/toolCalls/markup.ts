import { Option_isSome, Option_none, type Option, Option_some } from "../../core/types";
import { callFromItem, coerceCalls } from "./jsonProviders";
import { execAll, firstJson, matchBracket, removeOnce } from "./jsonScan";
import type { ParsedToolCalls, ToolCall } from "./types";

const XML_BLOCK_RE = /<((?:antml:)?(?:tool_calls?|function_calls?))\b[^>]*>([\s\S]*?)<\/\1\s*>/gi;
const FUNC_TAG_RE =
  /<\s*((?:antml:)?(?:function|tool|invoke))\b[^>]*\bname\s*=\s*["']([^"']+)["'][^>]*>([\s\S]*?)<\s*\/\s*\1\s*>/gi;
const PARAM_TAG_RE =
  /<\s*((?:antml:)?parameter)\b[^>]*\bname\s*=\s*["']([^"']+)["'][^>]*>([\s\S]*?)<\s*\/\s*\1\s*>/gi;
const TOOL_USE_XML_RE = /<tool_use\b[^>]*>([\s\S]*?)<\/tool_use\s*>/gi;
const TOOL_USE_NAME_RE = /<name\b[^>]*>([\s\S]*?)<\/name\s*>/i;
const TOOL_USE_INPUT_RE =
  /<(?:input|arguments|args)\b[^>]*>([\s\S]*?)<\/(?:input|arguments|args)\s*>/i;
const DSML_SEP_RE = /function\s*<\|tool[_\u2581]?sep\|>\s*([A-Za-z_][\w\-.]*)/i;
const DSML_TOKEN_RE = /<\|[^|]*\|>/g;

export function parseXmlCalls(
  inner: string,
  allowed: ReadonlySet<string>,
): Option<readonly ToolCall[]> {
  const calls: ToolCall[] = [];
  for (const match of execAll(FUNC_TAG_RE, inner)) {
    const name = match[2] ?? "";
    const body = match[3] ?? "";
    const params: Record<string, string> = {};
    for (const param of execAll(PARAM_TAG_RE, body)) {
      params[param[2] ?? ""] = (param[3] ?? "").trim();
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

function parseToolUseXml(text: string, allowed: ReadonlySet<string>): Option<ParsedToolCalls> {
  const calls: ToolCall[] = [];
  let remaining = text;
  for (const match of execAll(TOOL_USE_XML_RE, text)) {
    const body = match[1] ?? "";
    const nameMatch = TOOL_USE_NAME_RE.exec(body);
    const name = (nameMatch?.[1] ?? "").trim();
    if (!name) continue;
    const inputMatch = TOOL_USE_INPUT_RE.exec(body);
    let args: unknown = {};
    if (inputMatch?.[1]) {
      const rawInput = inputMatch[1].trim();
      const json = firstJson(rawInput);
      args = Option_isSome(json) ? json.v : rawInput;
    }
    const call = callFromItem({ name, arguments: args }, allowed);
    if (Option_isSome(call)) {
      calls.push(call.v);
      remaining = removeOnce(remaining, match[0]);
    }
  }
  return calls.length > 0
    ? Option_some({ content: remaining.trim(), toolCalls: Option_some(calls) })
    : Option_none;
}

export function extractMarkupToolCalls(
  text: string,
  allowed: ReadonlySet<string>,
): Option<ParsedToolCalls> {
  const blockCalls: ToolCall[] = [];
  let remaining = text;
  for (const match of execAll(XML_BLOCK_RE, text)) {
    const calls = parseXmlCalls(match[2] ?? "", allowed);
    if (Option_isSome(calls)) {
      blockCalls.push(...calls.v);
      remaining = removeOnce(remaining, match[0]);
    }
  }
  if (blockCalls.length > 0) {
    return Option_some({ content: remaining.trim(), toolCalls: Option_some(blockCalls) });
  }

  const bareCalls: ToolCall[] = [];
  remaining = text;
  for (const match of execAll(FUNC_TAG_RE, text)) {
    const single = parseXmlCalls(match[0], allowed);
    if (Option_isSome(single)) {
      bareCalls.push(...single.v);
      remaining = removeOnce(remaining, match[0]);
    }
  }
  if (bareCalls.length > 0) {
    return Option_some({ content: remaining.trim(), toolCalls: Option_some(bareCalls) });
  }

  return parseToolUseXml(text, allowed);
}

interface DsmlResult {
  calls: ToolCall[];
  start: number;
  end: number;
}

export function parseDsml(text: string, allowed: ReadonlySet<string>): Option<DsmlResult> {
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

export function stripDsmlTokens(text: string): string {
  return text.replace(DSML_TOKEN_RE, "");
}
