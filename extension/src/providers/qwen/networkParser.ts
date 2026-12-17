import { type Except, Except_map, type Option, Option_none, Option_some } from "@core/types";
import type { ExtractedTurn } from "../../types";
import {
  applyToolDelta,
  EMPTY_TOOL_ACC,
  formatToolAccFence,
  type ToolAccState,
} from "../shared/openaiSseTools";
import { foldSseJsonEvents, type SseParseError } from "../shared/sse";

// Qwen streams OpenAI-style SSE. Each `data:` line is a JSON object whose
// choices[0].delta carries an incremental token. Verified live schema:
//   delta.phase === "thinking_summary" -> reasoning; real text lives in
//       delta.extra.summary_thought.content (NOT delta.content, which is "")
//   delta.phase === "answer"           -> the reply; delta.content is the
//       incremental answer token to append
//   delta.tool_calls                   -> OpenAI-style streaming tool call deltas
//   delta.status === "finished"        -> terminal (no content)
// We keep only the "answer" phase and drop any "thinking*" phase.

export type QwenParseError = SseParseError;

interface QwenSseState {
  readonly chunks: readonly string[];
  readonly tools: ToolAccState;
}

function stepQwenEvent(state: QwenSseState, parsed: unknown): Option<QwenSseState> {
  if (!parsed || typeof parsed !== "object") return Option_none;
  const obj = parsed as Record<string, unknown>;
  if (!Array.isArray(obj.choices)) return Option_none;

  const first = obj.choices[0] as Record<string, unknown> | undefined;
  const delta = first?.delta as Record<string, unknown> | undefined;
  if (!delta) return Option_some(state);

  const phase = typeof delta.phase === "string" ? delta.phase : "";
  if (phase.startsWith("thinking")) return Option_some(state);

  const tools = applyToolDelta(state.tools, delta);
  const hasContent = typeof delta.content === "string" && delta.content.length > 0;
  const chunks = hasContent ? [...state.chunks, delta.content as string] : state.chunks;
  return Option_some({ chunks, tools });
}

export function parseQwenSse(raw: string): Except<QwenParseError, string> {
  return Except_map(
    foldSseJsonEvents<QwenSseState>(
      raw,
      () => ({ chunks: [], tools: EMPTY_TOOL_ACC }),
      stepQwenEvent
    ),
    (s) => {
      const text = s.chunks.join("");
      return text + formatToolAccFence(s.tools, text.length > 0);
    }
  );
}

export function isQwenGenerationCancelled(raw: string): boolean {
  for (const line of raw.split(/\r?\n/)) {
    const trimmed = line.trim();
    if (!trimmed.startsWith("data:")) continue;
    try {
      const event: unknown = JSON.parse(trimmed.slice(5).trim());
      if (event && typeof event === "object" && "response.stopped" in event) return true;
    } catch {
      // Ignore malformed/non-JSON SSE lines; parseQwenSse reports those separately.
    }
  }
  return false;
}

export function parseQwenRequestTurns(payload: unknown): ExtractedTurn[] {
  if (!payload || typeof payload !== "object") return [];
  const obj = payload as Record<string, unknown>;
  const messages = Array.isArray(obj.messages) ? obj.messages : [];
  return messages.flatMap((rawMsg, i): ExtractedTurn[] => {
    if (!rawMsg || typeof rawMsg !== "object") return [];
    const msg = rawMsg as Record<string, unknown>;
    if (msg.role !== "user") return [];
    const content = typeof msg.content === "string" ? msg.content.trim() : "";
    if (!content) return [];
    return [
      {
        id: typeof msg.fid === "string" ? msg.fid : `qwen_user_${Date.now()}_${i}`,
        type: "user",
        status: "completed",
        userContent: content,
        codeBlocks: [],
      },
    ];
  });
}
