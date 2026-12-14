import { type Except, Except_map, type Option, Option_none, Option_some } from "@core/types";
import type { ExtractedTurn } from "../../types";
import { foldSseJsonEvents, type SseParseError } from "../shared/sse";

function partsToText(parts: unknown[], sep = ""): string {
  const out: string[] = [];
  for (const p of parts) {
    if (typeof p === "string") {
      out.push(p);
    } else if (p && typeof p === "object") {
      const o = p as Record<string, unknown>;
      if (typeof o.text === "string") out.push(o.text);
    }
  }
  return out.join(sep);
}

function isTextDeltaPath(path: string | undefined): boolean {
  if (!path) return false;
  return (
    path === "/message/content/parts/0" ||
    /^\/message\/content\/parts\/\d+$/.test(path) ||
    path === "message/content/parts/0"
  );
}

interface ChatGptSseState {
  readonly currentPath: string;
  readonly chunks: readonly string[];
  readonly fullSnapshot: string;
}

function applyPatchItem(state: ChatGptSseState, item: Record<string, unknown>): ChatGptSseState {
  const currentPath = typeof item.p === "string" ? item.p : state.currentPath;
  const op = typeof item.o === "string" ? item.o.toLowerCase() : "append";
  const val = item.v;

  if (op === "remove") {
    return { ...state, currentPath };
  }

  if (
    typeof val === "string" &&
    (isTextDeltaPath(currentPath) || (!currentPath && op === "append"))
  ) {
    const chunks = op === "replace" || op === "set" ? [val] : [...state.chunks, val];
    return { ...state, currentPath, chunks };
  }

  if (Array.isArray(val) && isTextDeltaPath(currentPath)) {
    const joined = val.filter((v): v is string => typeof v === "string").join("");
    const chunks = joined ? [...state.chunks, joined] : state.chunks;
    return { ...state, currentPath, chunks };
  }

  return { ...state, currentPath };
}

function extractAssistantSnapshot(msg: Record<string, unknown>): string | null {
  const author = msg.author as Record<string, unknown> | undefined;
  const content = msg.content as Record<string, unknown> | undefined;
  if (
    author?.role === "assistant" &&
    content?.content_type === "text" &&
    Array.isArray(content.parts)
  ) {
    const text = partsToText(content.parts);
    return text || null;
  }
  return null;
}

export type ChatGptParseError = SseParseError;

function stepChatGptEvent(state: ChatGptSseState, parsed: unknown): Option<ChatGptSseState> {
  if (typeof parsed === "string") {
    const chunks = isTextDeltaPath(state.currentPath) ? [...state.chunks, parsed] : state.chunks;
    return Option_some({ ...state, chunks });
  }

  if (!parsed || typeof parsed !== "object") return Option_none;
  const obj = parsed as Record<string, unknown>;

  if (Array.isArray(obj.v)) {
    let next = state;
    for (const entry of obj.v) {
      if (entry && typeof entry === "object") {
        next = applyPatchItem(next, entry as Record<string, unknown>);
      }
    }
    return Option_some(next);
  }

  if ("v" in obj) {
    if (
      typeof obj.v === "string" &&
      (isTextDeltaPath(typeof obj.p === "string" ? obj.p : state.currentPath) ||
        (!("p" in obj) && !("o" in obj) && state.chunks.length > 0))
    ) {
      return Option_some(applyPatchItem(state, obj));
    }
    if (typeof obj.p === "string") {
      return Option_some(applyPatchItem(state, obj));
    }
    if (obj.v && typeof obj.v === "object" && !Array.isArray(obj.v)) {
      const inner = obj.v as Record<string, unknown>;
      const innerMsg = inner.message as Record<string, unknown> | undefined;
      const snap = innerMsg ? extractAssistantSnapshot(innerMsg) : null;
      if (snap) return Option_some({ ...state, fullSnapshot: snap });
    }
    return Option_some(state);
  }

  const msg = obj.message as Record<string, unknown> | undefined;
  if (msg && typeof msg === "object") {
    const snap = extractAssistantSnapshot(msg);
    if (snap) return Option_some({ ...state, fullSnapshot: snap });
  }
  return Option_some(state);
}

export function parseChatGptSse(raw: string): Except<ChatGptParseError, string> {
  return Except_map(
    foldSseJsonEvents<ChatGptSseState>(
      raw,
      () => ({ currentPath: "", chunks: [], fullSnapshot: "" }),
      stepChatGptEvent
    ),
    (s) => {
      const deltaCombined = s.chunks.join("");
      return deltaCombined.length >= s.fullSnapshot.length ? deltaCombined : s.fullSnapshot;
    }
  );
}

export function parseChatGptRequestTurns(payload: unknown): ExtractedTurn[] {
  if (!payload || typeof payload !== "object") return [];
  const obj = payload as Record<string, unknown>;
  if (!Array.isArray(obj.messages)) return [];

  return obj.messages.flatMap((rawMsg, i): ExtractedTurn[] => {
    if (!rawMsg || typeof rawMsg !== "object") return [];
    const msg = rawMsg as Record<string, unknown>;
    const author = msg.author as Record<string, unknown> | undefined;
    if (author?.role !== "user") return [];

    const content = msg.content as Record<string, unknown> | undefined;
    const parts = Array.isArray(content?.parts) ? content.parts : [];
    const text = partsToText(parts, "\n").trim();
    if (!text) return [];
    return [
      {
        id: typeof msg.id === "string" ? msg.id : `cgpt_user_${Date.now()}_${i}`,
        type: "user",
        status: "completed",
        userContent: text,
        codeBlocks: [],
      },
    ];
  });
}
