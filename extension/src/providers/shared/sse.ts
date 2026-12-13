import { type Except, Except_error, Except_ok, type Option, Option_isNone } from "@core/types";

export type SseParseError =
  | { type: "empty-input" }
  | { type: "no-data-lines" }
  | { type: "all-lines-unparsable"; dataLines: number };

/**
 * Pure fold over SSE `data:` JSON events (`[DONE]` and blank payloads skipped).
 * `step` returns `Option_none` when an event's shape is unparsable for the provider.
 */
export function foldSseJsonEvents<S>(
  raw: string,
  init: () => S,
  step: (state: S, parsed: unknown) => Option<S>
): Except<SseParseError, S> {
  if (!raw || raw.trim().length === 0) {
    return Except_error({ type: "empty-input" });
  }

  let state = init();
  let dataLines = 0;
  let unparsable = 0;

  for (const rawLine of raw.split(/\r?\n/)) {
    const line = rawLine.trim();
    if (!line.startsWith("data:")) continue;
    const dataStr = line.slice(5).trim();
    if (!dataStr || dataStr === "[DONE]") continue;
    dataLines += 1;

    let parsed: unknown;
    try {
      parsed = JSON.parse(dataStr);
    } catch {
      unparsable += 1;
      continue;
    }

    const next = step(state, parsed);
    if (Option_isNone(next)) {
      unparsable += 1;
      continue;
    }
    state = next.v;
  }

  if (dataLines === 0) {
    return Except_error({ type: "no-data-lines" });
  }
  if (unparsable === dataLines) {
    return Except_error({ type: "all-lines-unparsable", dataLines });
  }
  return Except_ok(state);
}
