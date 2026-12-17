import {
  type Option,
  Option_isNone,
  Option_isSome,
  Option_none,
  Option_some,
} from "../../../../core/types";

export interface TextSpan {
  start: number;
  end: number;
}

let callCounter = 0;

export function nextCallId(): string {
  callCounter += 1;
  return `call_${Date.now().toString(36)}_${callCounter.toString(36)}`;
}

export function isRecord(value: unknown): value is Record<string, unknown> {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}

export function nonEmptyString(value: unknown): Option<string> {
  return typeof value === "string" && value.length > 0 ? Option_some(value) : Option_none;
}

export function firstDefined<A>(...values: readonly (A | undefined)[]): Option<A> {
  for (const v of values) {
    if (v !== undefined) return Option_some(v);
  }
  return Option_none;
}

export function firstSome<A>(opts: readonly Option<A>[]): Option<A> {
  for (const o of opts) {
    if (Option_isSome(o)) return o;
  }
  return Option_none;
}

/** Lazy `<|>` / `asum` over `Option` producers (short-circuits on first `some`). */
export function firstSomeLazy<A>(thunks: readonly (() => Option<A>)[]): Option<A> {
  for (const thunk of thunks) {
    const res = thunk();
    if (Option_isSome(res)) return res;
  }
  return Option_none;
}

export function parseJsonSafe(raw: string): Option<unknown> {
  try {
    return Option_some(JSON.parse(raw) as unknown);
  } catch {
    return Option_none;
  }
}

type ParseResult<A> = Option<readonly [A, number]>;

const JSON_NUMBER_RE = /^-?(?:0|[1-9]\d*)(?:\.\d+)?(?:[eE][+-]?\d+)?/y;

function skipWs(src: string, pos: number): number {
  let i = pos;
  while (i < src.length) {
    const ch = src.charAt(i);
    if (ch !== " " && ch !== "\t" && ch !== "\n" && ch !== "\r") break;
    i += 1;
  }
  return i;
}

function parseJsonString(src: string, pos: number): ParseResult<string> {
  if (src.charAt(pos) !== '"') return Option_none;
  let i = pos + 1;
  let hasEscape = false;
  const parts: string[] = [];
  let sliceStart = i;

  while (i < src.length) {
    const ch = src.charAt(i);
    if (ch === '"') {
      if (!hasEscape) return Option_some([src.slice(pos + 1, i), i + 1] as const);
      parts.push(src.slice(sliceStart, i));
      return Option_some([parts.join(""), i + 1] as const);
    }
    if (ch === "\\") {
      hasEscape = true;
      parts.push(src.slice(sliceStart, i));
      const esc = src.charAt(i + 1);
      if (!esc) return Option_none;
      if (esc === "u") {
        const hex = src.slice(i + 2, i + 6);
        if (!/^[0-9a-fA-F]{4}$/.test(hex)) return Option_none;
        parts.push(String.fromCharCode(Number.parseInt(hex, 16)));
        i += 6;
      } else {
        const mapped =
          esc === '"'
            ? '"'
            : esc === "\\"
              ? "\\"
              : esc === "/"
                ? "/"
                : esc === "b"
                  ? "\b"
                  : esc === "f"
                    ? "\f"
                    : esc === "n"
                      ? "\n"
                      : esc === "r"
                        ? "\r"
                        : esc === "t"
                          ? "\t"
                          : esc;
        parts.push(mapped);
        i += 2;
      }
      sliceStart = i;
      continue;
    }
    i += 1;
  }
  return Option_none;
}

function parseJsonNumber(src: string, pos: number): ParseResult<number> {
  JSON_NUMBER_RE.lastIndex = pos;
  const m = JSON_NUMBER_RE.exec(src);
  if (!m) return Option_none;
  const n = Number(m[0]);
  return Number.isFinite(n) ? Option_some([n, pos + m[0].length] as const) : Option_none;
}

function parseJsonLiteral(src: string, pos: number): ParseResult<boolean | null> {
  if (src.startsWith("true", pos)) return Option_some([true, pos + 4] as const);
  if (src.startsWith("false", pos)) return Option_some([false, pos + 5] as const);
  if (src.startsWith("null", pos)) return Option_some([null, pos + 4] as const);
  return Option_none;
}

function parseJsonObject(
  src: string,
  pos: number,
  inArray: boolean
): ParseResult<Record<string, unknown>> {
  if (src.charAt(pos) !== "{") return Option_none;
  let cur = skipWs(src, pos + 1);
  const obj: Record<string, unknown> = {};
  if (src.charAt(cur) === "}") return Option_some([obj, cur + 1] as const);
  if (inArray && src.charAt(cur) === "]") return Option_some([obj, cur] as const);

  while (cur < src.length) {
    const keyRes = parseJsonString(src, cur);
    if (Option_isNone(keyRes)) return Option_none;
    const key = keyRes.v[0];
    cur = skipWs(src, keyRes.v[1]);
    if (src.charAt(cur) !== ":") return Option_none;
    cur = skipWs(src, cur + 1);

    const valRes = parseJsonValue(src, cur, false);
    if (Option_isNone(valRes)) return Option_none;
    obj[key] = valRes.v[0];
    cur = skipWs(src, valRes.v[1]);

    if (cur >= src.length) return Option_some([obj, cur] as const);
    const ch = src.charAt(cur);
    if (ch === "}") return Option_some([obj, cur + 1] as const);
    if (inArray && ch === "]") return Option_some([obj, cur] as const);
    if (ch === ",") {
      const afterComma = skipWs(src, cur + 1);
      if (afterComma >= src.length) return Option_some([obj, afterComma] as const);
      const next = src.charAt(afterComma);
      if (next === "}") return Option_some([obj, afterComma + 1] as const);
      // Missing `}` before `,` inside an array of objects: leave `,` for the enclosing array.
      if (inArray && (next === "{" || next === "[" || next === "]")) {
        return Option_some([obj, cur] as const);
      }
      cur = afterComma;
      continue;
    }
    return Option_none;
  }
  return Option_some([obj, cur] as const);
}

function parseJsonArray(src: string, pos: number): ParseResult<unknown[]> {
  if (src.charAt(pos) !== "[") return Option_none;
  let cur = skipWs(src, pos + 1);
  const items: unknown[] = [];
  if (src.charAt(cur) === "]") return Option_some([items, cur + 1] as const);

  while (cur < src.length) {
    const itemRes = parseJsonValue(src, cur, true);
    if (Option_isNone(itemRes)) return Option_none;
    items.push(itemRes.v[0]);
    cur = skipWs(src, itemRes.v[1]);

    if (cur >= src.length) return Option_some([items, cur] as const);
    const ch = src.charAt(cur);
    if (ch === "]") return Option_some([items, cur + 1] as const);
    if (ch === ",") {
      cur = skipWs(src, cur + 1);
      if (cur >= src.length) return Option_some([items, cur] as const);
      if (src.charAt(cur) === "]") return Option_some([items, cur + 1] as const);
      continue;
    }
    return Option_none;
  }
  return Option_some([items, cur] as const);
}

function parseJsonValue(src: string, pos: number, inArray = false): ParseResult<unknown> {
  const cur = skipWs(src, pos);
  const ch = src.charAt(cur);
  if (ch === "{") return parseJsonObject(src, cur, inArray);
  if (ch === "[") return parseJsonArray(src, cur);
  if (ch === '"') return parseJsonString(src, cur);
  if (ch === "-" || (ch >= "0" && ch <= "9")) return parseJsonNumber(src, cur);
  return parseJsonLiteral(src, cur);
}

/**
 * Single-pass recursive-descent JSON parser (`Option<[value, nextPos]>`),
 * tolerating omitted closing `}` before `,`/`]` in object arrays, trailing commas,
 * and unclosed trailing containers without intermediate string rewriting.
 */
export function parseJsonLenient(raw: string): Option<unknown> {
  const strict = parseJsonSafe(raw);
  if (Option_isSome(strict)) return strict;
  const trimmed = raw.trim();
  if (!trimmed) return Option_none;

  const firstRes = parseJsonValue(trimmed, 0, trimmed.charAt(0) === "{");
  if (Option_isNone(firstRes)) return Option_none;
  let cur = skipWs(trimmed, firstRes.v[1]);
  if (cur === trimmed.length) return Option_some(firstRes.v[0]);

  // Comma-separated top-level objects without outer `[...]`
  if (trimmed.charAt(cur) === ",") {
    const items: unknown[] = [firstRes.v[0]];
    while (trimmed.charAt(cur) === ",") {
      cur = skipWs(trimmed, cur + 1);
      if (cur === trimmed.length) return Option_some(items);
      const nextRes = parseJsonValue(trimmed, cur, true);
      if (Option_isNone(nextRes)) return Option_none;
      items.push(nextRes.v[0]);
      cur = skipWs(trimmed, nextRes.v[1]);
    }
    if (cur === trimmed.length) return Option_some(items);
  }
  return Option_none;
}

export function execAll(re: RegExp, text: string): RegExpExecArray[] {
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
export function matchBracket(text: string, start: number): Option<number> {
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

export function jsonBlockSpans(text: string): ReadonlyArray<TextSpan & { text: string }> {
  const blocks: Array<TextSpan & { text: string }> = [];
  for (let i = 0; i < text.length; i += 1) {
    const ch = text.charAt(i);
    if (ch === "{" || ch === "[") {
      const end = matchBracket(text, i);
      if (Option_isSome(end)) {
        blocks.push({ start: i, end: end.v + 1, text: text.slice(i, end.v + 1) });
        i = end.v;
      }
    }
  }
  return blocks;
}

export function jsonBlocks(text: string): string[] {
  return jsonBlockSpans(text).map((s) => s.text);
}

export function firstJson(text: string): Option<unknown> {
  for (const span of jsonBlockSpans(text)) {
    const parsed = parseJsonSafe(span.text);
    if (Option_isSome(parsed)) return parsed;
  }
  return Option_none;
}

export function removeSpans(text: string, spans: readonly TextSpan[]): string {
  if (spans.length === 0) return text;
  const sorted = [...spans].sort((a, b) => a.start - b.start);
  const parts: string[] = [];
  let cursor = 0;
  for (const span of sorted) {
    if (span.start > cursor) parts.push(text.slice(cursor, span.start));
    if (span.end > cursor) cursor = span.end;
  }
  if (cursor < text.length) parts.push(text.slice(cursor));
  return parts.join("");
}

export function removeOnce(haystack: string, needle: string): string {
  const index = haystack.indexOf(needle);
  if (index < 0) return haystack;
  return removeSpans(haystack, [{ start: index, end: index + needle.length }]);
}
