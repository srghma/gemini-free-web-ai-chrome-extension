/**
 * Tool-calling parser for web-chat & API payloads:
 * - fenced ```tool_calls / ```json blocks
 * - OpenAI `tools` (`tool_calls`, `function_call`, Responses `function_call`)
 * - Anthropic `tool_use` (JSON `content` blocks and `<function_calls>/<invoke>` XML)
 * - Gemini `functionCall` (`parts` / `candidates`)
 * - DeepSeek DSML, bare-in-prose JSON, whole-reply JSON
 *
 * Uses `Option` ADTs from `core/types.ts`; never throws for control flow.
 */

import { Option_isSome, Option_none, Option_some } from "../core/types";
import { coerceCalls } from "./toolCalls/jsonProviders";
import { execAll, jsonBlocks, removeOnce } from "./toolCalls/jsonScan";
import { extractMarkupToolCalls, parseDsml, stripDsmlTokens } from "./toolCalls/markup";
import type { ParsedToolCalls } from "./toolCalls/types";

export type {
  NormalizedToolSpec,
  ParsedToolCalls,
  ToolCall,
  ToolCallFunction,
} from "./toolCalls/types";
export { buildToolInstructions, normalizeToolSpecs } from "./toolCalls/instructions";

const FENCE_RE = /```[a-zA-Z_]*\s*\n?([\s\S]*?)```/g;

/**
 * Split a model reply into visible prose and normalized `ToolCall`s.
 *
 * Precedence: fenced block (last first — reasoning usually precedes the
 * actual call), then XML/DSML markup, then any balanced JSON block in prose,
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

  // 2. XML (<tool_calls>, <function_calls>, <invoke>, <tool_use>) / DSML markup.
  const markup = extractMarkupToolCalls(text, allowed);
  if (Option_isSome(markup)) return markup.v;

  const dsml = parseDsml(text, allowed);
  if (Option_isSome(dsml)) {
    const cleaned = stripDsmlTokens(text.slice(0, dsml.v.start) + text.slice(dsml.v.end));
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
