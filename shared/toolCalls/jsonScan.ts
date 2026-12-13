import { Option_isSome, Option_none, type Option, Option_some } from "../../core/types";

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

export function firstSome(opts: readonly Option<string>[]): Option<string> {
  for (const o of opts) {
    if (Option_isSome(o)) return o;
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

export function jsonBlocks(text: string): string[] {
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

export function firstJson(text: string): Option<unknown> {
  for (const block of jsonBlocks(text)) {
    try {
      return Option_some(JSON.parse(block) as unknown);
    } catch {
      // keep looking
    }
  }
  return Option_none;
}

export function removeOnce(haystack: string, needle: string): string {
  const index = haystack.indexOf(needle);
  if (index < 0) return haystack;
  return haystack.slice(0, index) + haystack.slice(index + needle.length);
}
