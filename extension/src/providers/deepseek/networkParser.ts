import { type Except, Except_map, type Option, Option_none, Option_some } from "@core/types";
import type { ExtractedTurn } from "../../types";
import {
  applyToolDelta,
  EMPTY_TOOL_ACC,
  formatToolAccFence,
  type ToolAccState,
} from "../shared/openaiSseTools";
import { foldSseJsonEvents, type SseParseError } from "../shared/sse";

function isResponseContentPath(
  path: string,
  fragmentTypes: ReadonlyMap<string, string>,
  lastFragmentIndex: number
): boolean {
  if (!path) return false;
  if (path === "response/content" || path === "/response/content") return true;
  const fragMatch = path.match(/^\/?response\/fragments\/(-?\d+)\/content$/);
  const raw = fragMatch?.[1];
  if (raw === undefined) return false;
  let idx = Number.parseInt(raw, 10);
  if (!Number.isFinite(idx)) return false;
  if (idx < 0) {
    if (lastFragmentIndex < 0) return true;
    idx = lastFragmentIndex + idx + 1;
  }
  return fragmentTypes.get(String(idx)) !== "THINK";
}

export type DeepSeekParseError = SseParseError;

interface DeepSeekSseState {
  readonly currentPath: string;
  readonly lastFragmentIndex: number;
  readonly fragmentTypes: ReadonlyMap<string, string>;
  readonly chunks: readonly string[];
  readonly thinkingChunks: readonly string[];
  readonly tools: ToolAccState;
}

function ingestFragmentList(
  state: DeepSeekSseState,
  fragments: readonly unknown[],
  nextPath: string
): DeepSeekSseState {
  const fragmentTypes = new Map(state.fragmentTypes);
  const addedChunks: string[] = [];
  const addedThinkingChunks: string[] = [];
  fragments.forEach((frag, idx) => {
    if (frag && typeof frag === "object") {
      const f = frag as Record<string, unknown>;
      if (typeof f.type === "string") fragmentTypes.set(String(idx), f.type);
      if (typeof f.content === "string" && f.content) {
        if (f.type === "THINK") addedThinkingChunks.push(f.content);
        else addedChunks.push(f.content);
      }
    }
  });
  return {
    ...state,
    currentPath: nextPath,
    lastFragmentIndex: fragments.length - 1,
    fragmentTypes,
    chunks: addedChunks.length > 0 ? [...state.chunks, ...addedChunks] : state.chunks,
    thinkingChunks:
      addedThinkingChunks.length > 0
        ? [...state.thinkingChunks, ...addedThinkingChunks]
        : state.thinkingChunks,
  };
}

function isThinkingContentPath(
  path: string,
  fragmentTypes: ReadonlyMap<string, string>,
  lastFragmentIndex: number
): boolean {
  if (path === "response/thinking_content" || path === "/response/thinking_content") return true;
  const fragMatch = path.match(/^\/?response\/fragments\/(-?\d+)\/content$/);
  const raw = fragMatch?.[1];
  if (raw === undefined) return false;
  let idx = Number.parseInt(raw, 10);
  if (!Number.isFinite(idx)) return false;
  if (idx < 0) {
    if (lastFragmentIndex < 0) return false;
    idx = lastFragmentIndex + idx + 1;
  }
  return fragmentTypes.get(String(idx)) === "THINK";
}

function stepDeepSeekEvent(state: DeepSeekSseState, parsed: unknown): Option<DeepSeekSseState> {
  if (!parsed || typeof parsed !== "object") return Option_none;
  const obj = parsed as Record<string, unknown>;

  if (Array.isArray(obj.choices)) {
    const first = obj.choices[0] as Record<string, unknown> | undefined;
    const delta = first?.delta as Record<string, unknown> | undefined;
    const tools = delta ? applyToolDelta(state.tools, delta) : state.tools;
    const content = typeof delta?.content === "string" ? delta.content : "";
    const isThinking = typeof delta?.phase === "string" && delta.phase.startsWith("thinking");
    return Option_some({
      ...state,
      tools,
      chunks: content && !isThinking ? [...state.chunks, content] : state.chunks,
      thinkingChunks: content && isThinking ? [...state.thinkingChunks, content] : state.thinkingChunks,
    });
  }

  const currentPath = typeof obj.p === "string" ? obj.p : state.currentPath;

  if (
    (currentPath === "response/fragments" || currentPath === "/response/fragments") &&
    Array.isArray(obj.v)
  ) {
    return Option_some(ingestFragmentList(state, obj.v, currentPath));
  }

  if (obj.v && typeof obj.v === "object" && !Array.isArray(obj.v)) {
    const vObj = obj.v as Record<string, unknown>;
    const resp = vObj.response as Record<string, unknown> | undefined;
    if (resp && Array.isArray(resp.fragments)) {
      return Option_some(ingestFragmentList(state, resp.fragments, currentPath));
    }
    return Option_some({ ...state, currentPath });
  }

  if (typeof obj.v === "string") {
    const pathToCheck = typeof obj.p === "string" ? obj.p : currentPath;
    const isThinking = isThinkingContentPath(
      pathToCheck,
      state.fragmentTypes,
      state.lastFragmentIndex
    );
    if (
      isThinking ||
      isResponseContentPath(pathToCheck, state.fragmentTypes, state.lastFragmentIndex)
    ) {
      const op = typeof obj.o === "string" ? obj.o.toUpperCase() : "APPEND";
      if (isThinking) {
        const thinkingChunks =
          op === "SET" && typeof obj.p === "string"
            ? [obj.v]
            : [...state.thinkingChunks, obj.v];
        return Option_some({ ...state, currentPath, thinkingChunks });
      }
      const reset = op === "SET" && state.chunks.length > 0 && typeof obj.p === "string";
      const chunks = reset ? [obj.v] : [...state.chunks, obj.v];
      return Option_some({ ...state, currentPath, chunks });
    }
  }

  return Option_some({ ...state, currentPath });
}

export function parseDeepSeekSse(raw: string): Except<DeepSeekParseError, string> {
  return Except_map(
    foldSseJsonEvents<DeepSeekSseState>(
      raw,
      () => ({
        currentPath: "",
        lastFragmentIndex: -1,
        fragmentTypes: new Map(),
        chunks: [],
        thinkingChunks: [],
        tools: EMPTY_TOOL_ACC,
      }),
      stepDeepSeekEvent
    ),
    (s) => {
      const text = s.chunks.join("");
      const responseText = text || s.thinkingChunks.join("");
      return responseText + formatToolAccFence(s.tools, responseText.length > 0);
    }
  );
}

/**
 * True when the stream ended because DeepSeek's server could not produce a
 * reply (e.g. "Servidor no disponible temporalmente"). In that case the UI
 * shows a "Continuar" button and we should click it automatically after a
 * delay instead of reporting a hard error.
 *
 * Signature observed in captured frames:
 *   data: {"p":"response/status","o":"SET","v":"INCOMPLETE"}
 *   event: hint
 *   data: {"type":"error","content":"Servidor no disponible temporalmente.",
 *          "clear_response":false,"finish_reason":"generation_err"}
 *
 * We require BOTH markers so a plain user-initiated stop (which may also emit
 * response/status=INCOMPLETE without a hint) is not misclassified as a
 * recoverable server error.
 */
export function isDeepSeekTransientError(raw: string): boolean {
  let sawIncomplete = false;
  let sawErrorHint = false;
  for (const rawLine of raw.split(/\r?\n/)) {
    const line = rawLine.trim();
    if (!line.startsWith("data:")) continue;
    const dataStr = line.slice(5).trim();
    if (!dataStr || dataStr === "[DONE]") continue;
    let parsed: unknown;
    try {
      parsed = JSON.parse(dataStr);
    } catch {
      continue;
    }
    if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) continue;
    const obj = parsed as Record<string, unknown>;
    if (obj.p === "response/status" && obj.o === "SET" && obj.v === "INCOMPLETE") {
      sawIncomplete = true;
    }
    if (obj.type === "error" && typeof obj.finish_reason === "string") {
      sawErrorHint = true;
    }
  }
  return sawIncomplete && sawErrorHint;
}

export function parseDeepSeekRequestTurns(payload: unknown): ExtractedTurn[] {
  if (!payload || typeof payload !== "object") return [];
  const obj = payload as Record<string, unknown>;
  const prompt = typeof obj.prompt === "string" ? obj.prompt.trim() : "";
  if (!prompt) return [];
  return [
    {
      id: `ds_user_${Date.now()}`,
      type: "user",
      status: "completed",
      userContent: prompt,
      codeBlocks: [],
    },
  ];
}
