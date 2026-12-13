/**
 * Tool-calling parser for web-chat & API payloads:
 * - fenced ```tool_calls / ```json blocks and fenceless `tool_calls` blocks
 * - OpenAI `tools` (`tool_calls`, `function_call`, Responses `function_call`)
 * - Anthropic `tool_use` (JSON `content` blocks and `<function_calls>/<invoke>` XML)
 * - Gemini `functionCall` (`parts` / `candidates`)
 * - DeepSeek DSML, bare-in-prose JSON, whole-reply JSON
 *
 * Uses `Option` ADTs from `core/types.ts`; never throws for control flow.
 */

import { Option_bind, Option_getD, Option_isSome, Option_none, Option_some } from "../core/types";
import { type ResponseToken, scanResponseTokens } from "./responseBlocks";
import { callsFromData, coerceCalls } from "./toolCalls/jsonProviders";
import {
  firstSomeLazy,
  jsonBlockSpans,
  parseJsonLenient,
  removeOnce,
  removeSpans,
} from "./toolCalls/jsonScan";
import { extractMarkupToolCalls, parseDsml, stripDsmlTokens } from "./toolCalls/markup";
import type { ParsedToolCalls } from "./toolCalls/types";

export type {
  NormalizedToolSpec,
  ParsedToolCalls,
  ToolCall,
  ToolCallFunction,
} from "./toolCalls/types";
export { buildToolInstructions, normalizeToolSpecs } from "./toolCalls/instructions";

/**
 * Split a model reply into visible prose and normalized `ToolCall`s using
 * already-scanned `ResponseToken[]` (avoiding redundant scans).
 */
export function parseToolCallsFromTokens(
  text: string,
  tokens: readonly ResponseToken[],
  allowedNames?: Iterable<string>,
): ParsedToolCalls {
  if (!text) return { content: text, toolCalls: Option_none };
  const normalized = text.replace(/\r\n/g, "\n");
  const allowed: ReadonlySet<string> = new Set(allowedNames ?? []);

  const result = firstSomeLazy<ParsedToolCalls>([
    // 1. Fenced & bare `tool_calls` blocks from canonical scanner, last first.
    () => {
      const codeTokens = tokens.filter(
        (tok): tok is Extract<ResponseToken, { t: "code_block" }> => tok.t === "code_block",
      );
      for (let i = codeTokens.length - 1; i >= 0; i -= 1) {
        const tok = codeTokens[i];
        if (!tok) continue;
        const calls = coerceCalls(tok.code, allowed);
        if (Option_isSome(calls)) {
          return Option_some({
            content: removeOnce(normalized, tok.raw).trim(),
            toolCalls: calls,
          });
        }
      }
      return Option_none;
    },
    // 2. XML (<tool_calls>, <function_calls>, <invoke>, <tool_use>) / DSML markup.
    () => extractMarkupToolCalls(text, allowed),
    () => {
      const dsml = parseDsml(text, allowed);
      if (!Option_isSome(dsml)) return Option_none;
      const cleaned = stripDsmlTokens(removeSpans(text, [{ start: dsml.v.start, end: dsml.v.end }]));
      return Option_some({ content: cleaned.trim(), toolCalls: Option_some(dsml.v.calls) });
    },
    // 3. Any balanced JSON block embedded in prose (stripped by span, no indexOf).
    () => {
      for (const span of jsonBlockSpans(text)) {
        const calls = coerceCalls(span.text, allowed);
        if (Option_isSome(calls)) {
          return Option_some({
            content: removeSpans(text, [span]).trim(),
            toolCalls: calls,
          });
        }
      }
      return Option_none;
    },
    // 4. The whole reply is JSON.
    () => {
      const calls = Option_bind(parseJsonLenient(text), (parsed) => callsFromData(parsed, allowed));
      return Option_isSome(calls)
        ? Option_some({ content: "", toolCalls: calls })
        : Option_none;
    },
  ]);

  return Option_getD(result, { content: text, toolCalls: Option_none });
}

export function parseToolCalls(text: string, allowedNames?: Iterable<string>): ParsedToolCalls {
  if (!text) return { content: text, toolCalls: Option_none };
  return parseToolCallsFromTokens(text, scanResponseTokens(text), allowedNames);
}

export function hasToolCalls(parsed: ParsedToolCalls): boolean {
  return Option_isSome(parsed.toolCalls) && parsed.toolCalls.v.length > 0;
}
