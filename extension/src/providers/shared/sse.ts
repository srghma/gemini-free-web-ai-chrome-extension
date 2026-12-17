import { type Except, Except_error, Except_ok, type Option, Option_isNone } from "@core/types";

export type SseParseError =
  | { type: "empty-input" }
  | { type: "no-data-lines" }
  | { type: "all-lines-unparsable"; dataLines: number }
  | {
      type: "unparsable-event";
      lineIndex: number;
      eventName: string | null;
      reason: string;
      rawData: string;
      errorCount: number;
      dataLines: number;
    };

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

/**
 * Strict SSE JSON fold: passes SSE `event:` name to `step` and fails with
 * detailed context if ANY data line is invalid JSON or rejected by `step`.
 */
export function foldSseJsonEventsStrict<S>(
  raw: string,
  init: () => S,
  step: (state: S, parsed: unknown, eventName: string | null) => Except<string, S>
): Except<SseParseError, S> {
  if (!raw || raw.trim().length === 0) {
    return Except_error({ type: "empty-input" });
  }

  let state = init();
  let dataLines = 0;
  let errorCount = 0;
  let currentEvent: string | null = null;
  let firstError: {
    lineIndex: number;
    eventName: string | null;
    reason: string;
    rawData: string;
  } | null = null;

  const lines = raw.split(/\r?\n/);
  for (let i = 0; i < lines.length; i += 1) {
    const line = (lines[i] ?? "").trim();
    if (line === "") {
      currentEvent = null;
      continue;
    }
    if (line.startsWith("event:")) {
      currentEvent = line.slice(6).trim() || null;
      continue;
    }
    if (!line.startsWith("data:")) continue;

    const dataStr = line.slice(5).trim();
    if (!dataStr || dataStr === "[DONE]") continue;
    dataLines += 1;

    let parsed: unknown;
    try {
      parsed = JSON.parse(dataStr);
    } catch (err) {
      errorCount += 1;
      if (!firstError) {
        firstError = {
          lineIndex: i + 1,
          eventName: currentEvent,
          reason: `Invalid JSON: ${err instanceof Error ? err.message : String(err)}`,
          rawData: dataStr.slice(0, 300),
        };
      }
      continue;
    }

    const next = step(state, parsed, currentEvent);
    if (next.t === "error") {
      errorCount += 1;
      if (!firstError) {
        firstError = {
          lineIndex: i + 1,
          eventName: currentEvent,
          reason: next.error,
          rawData: dataStr.slice(0, 300),
        };
      }
      continue;
    }
    state = next.v;
  }

  if (dataLines === 0) {
    return Except_error({ type: "no-data-lines" });
  }
  if (errorCount === dataLines) {
    return Except_error({ type: "all-lines-unparsable", dataLines });
  }
  if (firstError) {
    return Except_error({
      type: "unparsable-event",
      ...firstError,
      errorCount,
      dataLines,
    });
  }
  return Except_ok(state);
}
