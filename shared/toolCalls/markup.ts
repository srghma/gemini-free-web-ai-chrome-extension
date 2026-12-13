import {
  Option_getD,
  Option_isSome,
  Option_map,
  Option_none,
  type Option,
  Option_some,
} from "../../core/types";
import { callFromItem, coerceCalls } from "./jsonProviders";
import {
  type TextSpan,
  execAll,
  firstJson,
  firstSomeLazy,
  matchBracket,
  parseJsonSafe,
  removeSpans,
} from "./jsonScan";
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
    const args: unknown =
      Object.keys(params).length > 0 ? params : Option_getD<unknown>(firstJson(body), {});
    const call = callFromItem({ name, arguments: args }, allowed);
    if (Option_isSome(call)) calls.push(call.v);
  }
  if (calls.length > 0) return Option_some(calls);
  return coerceCalls(inner, allowed);
}

function collectMarkupMatches(
  text: string,
  re: RegExp,
  extract: (match: RegExpExecArray) => Option<readonly ToolCall[]>,
): Option<ParsedToolCalls> {
  const calls: ToolCall[] = [];
  const spans: TextSpan[] = [];
  for (const match of execAll(re, text)) {
    const extracted = extract(match);
    if (Option_isSome(extracted)) {
      calls.push(...extracted.v);
      spans.push({ start: match.index, end: match.index + match[0].length });
    }
  }
  return calls.length > 0
    ? Option_some({
        content: removeSpans(text, spans).trim(),
        toolCalls: Option_some(calls),
      })
    : Option_none;
}

function parseToolUseBody(body: string, allowed: ReadonlySet<string>): Option<readonly ToolCall[]> {
  const name = (TOOL_USE_NAME_RE.exec(body)?.[1] ?? "").trim();
  if (!name) return Option_none;
  const inputMatch = TOOL_USE_INPUT_RE.exec(body);
  const rawInput = inputMatch?.[1]?.trim() ?? "";
  const args: unknown = rawInput ? Option_getD<unknown>(firstJson(rawInput), rawInput) : {};
  return Option_map(callFromItem({ name, arguments: args }, allowed), (c) => [c]);
}

export function extractMarkupToolCalls(
  text: string,
  allowed: ReadonlySet<string>,
): Option<ParsedToolCalls> {
  return firstSomeLazy([
    () => collectMarkupMatches(text, XML_BLOCK_RE, (m) => parseXmlCalls(m[2] ?? "", allowed)),
    () => collectMarkupMatches(text, FUNC_TAG_RE, (m) => parseXmlCalls(m[0], allowed)),
    () => collectMarkupMatches(text, TOOL_USE_XML_RE, (m) => parseToolUseBody(m[1] ?? "", allowed)),
  ]);
}

export interface DsmlResult {
  calls: ToolCall[];
  start: number;
  end: number;
}

function findJsonOpener(text: string, from: number): Option<number> {
  for (let i = from; i < text.length; i += 1) {
    const ch = text.charAt(i);
    if (ch === "{" || ch === "[") return Option_some(i);
  }
  return Option_none;
}

export function parseDsml(text: string, allowed: ReadonlySet<string>): Option<DsmlResult> {
  const match = DSML_SEP_RE.exec(text);
  if (!match) return Option_none;
  const name = match[1] ?? "";
  const afterHeader = match.index + match[0].length;

  const jsonMatch: { args: unknown; end: number } = (() => {
    const opener = findJsonOpener(text, afterHeader);
    if (!Option_isSome(opener)) return { args: {}, end: afterHeader };
    const close = matchBracket(text, opener.v);
    if (!Option_isSome(close)) return { args: {}, end: afterHeader };
    const parsed = parseJsonSafe(text.slice(opener.v, close.v + 1));
    return Option_isSome(parsed)
      ? { args: parsed.v, end: close.v + 1 }
      : { args: {}, end: afterHeader };
  })();

  return Option_map(callFromItem({ name, arguments: jsonMatch.args }, allowed), (call) => ({
    calls: [call],
    start: match.index,
    end: jsonMatch.end,
  }));
}

export function stripDsmlTokens(text: string): string {
  return text.replace(DSML_TOKEN_RE, "");
}
