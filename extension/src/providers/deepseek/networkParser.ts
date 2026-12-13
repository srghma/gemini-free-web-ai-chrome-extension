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
  readonly tools: ToolAccState;
}

function ingestFragmentList(
  state: DeepSeekSseState,
  fragments: readonly unknown[],
  nextPath: string
): DeepSeekSseState {
  const fragmentTypes = new Map(state.fragmentTypes);
  const addedChunks: string[] = [];
  fragments.forEach((frag, idx) => {
    if (frag && typeof frag === "object") {
      const f = frag as Record<string, unknown>;
      if (typeof f.type === "string") fragmentTypes.set(String(idx), f.type);
      if (f.type !== "THINK" && typeof f.content === "string" && f.content) {
        addedChunks.push(f.content);
      }
    }
  });
  return {
    ...state,
    currentPath: nextPath,
    lastFragmentIndex: fragments.length - 1,
    fragmentTypes,
    chunks: addedChunks.length > 0 ? [...state.chunks, ...addedChunks] : state.chunks,
  };
}

function stepDeepSeekEvent(state: DeepSeekSseState, parsed: unknown): Option<DeepSeekSseState> {
  if (!parsed || typeof parsed !== "object") return Option_none;
  const obj = parsed as Record<string, unknown>;

  if (Array.isArray(obj.choices)) {
    const first = obj.choices[0] as Record<string, unknown> | undefined;
    const delta = first?.delta as Record<string, unknown> | undefined;
    const tools = delta ? applyToolDelta(state.tools, delta) : state.tools;
    const chunks =
      typeof delta?.content === "string" ? [...state.chunks, delta.content] : state.chunks;
    return Option_some({ ...state, tools, chunks });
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
    if (isResponseContentPath(pathToCheck, state.fragmentTypes, state.lastFragmentIndex)) {
      const op = typeof obj.o === "string" ? obj.o.toUpperCase() : "APPEND";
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
        tools: EMPTY_TOOL_ACC,
      }),
      stepDeepSeekEvent
    ),
    (s) => {
      const text = s.chunks.join("");
      return text + formatToolAccFence(s.tools, text.length > 0);
    }
  );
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
