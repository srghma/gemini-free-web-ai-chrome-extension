import {
  Option_bind,
  Option_getD,
  Option_isNone,
  Option_isSome,
  Option_none,
  type Option,
  Option_some,
} from "@core/types";
import {
  firstDefined,
  firstSome,
  firstSomeLazy,
  isRecord,
  jsonBlocks,
  nextCallId,
  nonEmptyString,
  parseJsonLenient,
} from "./jsonScan";
import type { ToolCall } from "./types";

const NON_TOOL_BLOCK_TYPES = new Set([
  "text",
  "thinking",
  "reasoning",
  "redacted_thinking",
  "tool_result",
  "output_text",
  "input_text",
]);

function extractId(item: Record<string, unknown>, fn: Record<string, unknown>): string {
  return Option_getD(
    firstSome([
      nonEmptyString(item["id"]),
      nonEmptyString(item["call_id"]),
      nonEmptyString(fn["id"]),
    ]),
    nextCallId(),
  );
}

export function callFromItem(item: unknown, allowed: ReadonlySet<string>): Option<ToolCall> {
  if (!isRecord(item)) return Option_none;
  if (typeof item["type"] === "string" && NON_TOOL_BLOCK_TYPES.has(item["type"].toLowerCase())) {
    return Option_none;
  }

  const fnCandidate = item["function"] ?? item["function_call"] ?? item["functionCall"];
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

  const args = Option_getD<unknown>(
    firstDefined(
      item["arguments"],
      fn["arguments"],
      item["parameters"],
      item["args"],
      fn["args"],
      item["input"],
      fn["input"],
    ),
    {},
  );

  const argsString = typeof args === "string" ? args : JSON.stringify(args);
  return Option_some({
    id: extractId(item, fn),
    type: "function",
    function: { name: name.v, arguments: argsString },
  });
}

function collectFromArray(
  items: readonly unknown[],
  allowed: ReadonlySet<string>,
  depth: number,
): Option<readonly ToolCall[]> {
  const calls: ToolCall[] = [];
  for (const item of items) {
    const direct = callFromItem(item, allowed);
    if (Option_isSome(direct)) {
      calls.push(direct.v);
      continue;
    }
    if (isRecord(item) || Array.isArray(item)) {
      const nested = callsFromData(item, allowed, depth + 1);
      if (Option_isSome(nested)) calls.push(...nested.v);
    }
  }
  return calls.length > 0 ? Option_some(calls) : Option_none;
}

export function callsFromData(
  data: unknown,
  allowed: ReadonlySet<string>,
  depth = 0,
): Option<readonly ToolCall[]> {
  if (depth > 5) return Option_none;
  if (Array.isArray(data)) return collectFromArray(data, allowed, depth);
  if (!isRecord(data)) return Option_none;

  return firstSomeLazy<readonly ToolCall[]>([
    () =>
      Array.isArray(data["choices"])
        ? collectFromArray(
            data["choices"].map((c) => (isRecord(c) ? (c["message"] ?? c["delta"] ?? c) : c)),
            allowed,
            depth + 1,
          )
        : Option_none,
    () =>
      Array.isArray(data["candidates"])
        ? collectFromArray(
            data["candidates"].map((c) => (isRecord(c) ? (c["content"] ?? c) : c)),
            allowed,
            depth + 1,
          )
        : Option_none,
    () => {
      const container =
        data["tool_calls"] ??
        data["tool_call"] ??
        data["function_call"] ??
        data["functionCall"] ??
        data["calls"] ??
        data["output"] ??
        data["content"] ??
        data["parts"];
      if (Array.isArray(container)) return collectFromArray(container, allowed, depth + 1);
      if (isRecord(container)) return callsFromData(container, allowed, depth + 1);
      return Option_none;
    },
    () =>
      isRecord(data["message"]) ? callsFromData(data["message"], allowed, depth + 1) : Option_none,
    () => {
      const single = callFromItem(data, allowed);
      return Option_isSome(single) ? Option_some([single.v]) : Option_none;
    },
  ]);
}

export function coerceCalls(
  raw: string,
  allowed: ReadonlySet<string>,
): Option<readonly ToolCall[]> {
  const trimmed = raw.trim();
  if (!trimmed) return Option_none;

  const seen = new Set<string>([trimmed]);
  const candidates: string[] = [trimmed];
  for (const block of jsonBlocks(trimmed)) {
    if (!seen.has(block)) {
      seen.add(block);
      candidates.push(block);
    }
  }
  for (const candidate of candidates) {
    const calls = Option_bind(parseJsonLenient(candidate), (parsed) =>
      callsFromData(parsed, allowed),
    );
    if (Option_isSome(calls)) return calls;
  }
  return Option_none;
}
