import { type Except, Except_error, Except_ok } from "@core/types";
import type { ExtractedTurn } from "../../types";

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

function applyPatchItem(
  item: Record<string, unknown>,
  state: { currentPath: string; chunks: string[]; fullSnapshot: string }
): void {
  const path = typeof item.p === "string" ? item.p : state.currentPath;
  if (typeof item.p === "string") {
    state.currentPath = item.p;
  }
  const op = typeof item.o === "string" ? item.o.toLowerCase() : "append";
  const val = item.v;

  if (typeof val === "string" && (isTextDeltaPath(path) || (!path && op === "append"))) {
    if (op === "replace" || op === "set") {
      state.chunks = [val];
    } else {
      state.chunks.push(val);
    }
    return;
  }

  if (Array.isArray(val) && isTextDeltaPath(path)) {
    const joined = val.filter((v): v is string => typeof v === "string").join("");
    if (joined) state.chunks.push(joined);
  }
}

// ChatGPT streams delta-v1 patches over SSE. Failure modes are modelled as a
// tagged union (see PLAN.md "No exceptions for control flow"). An empty
// but well-formed stream that happens to carry no answer text is
// `Except_ok("")`, not an error — it is a legitimate intermediate state.

export type ChatGptParseError =
  | { type: "empty-input" }
  | { type: "no-data-lines" }
  | { type: "all-lines-unparsable"; dataLines: number };

export function parseChatGptSse(raw: string): Except<ChatGptParseError, string> {
  if (!raw || raw.trim().length === 0) {
    return Except_error({ type: "empty-input" });
  }

  const state = {
    currentPath: "",
    chunks: [] as string[],
    fullSnapshot: "",
  };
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

    if (typeof parsed === "string") {
      if (isTextDeltaPath(state.currentPath)) {
        state.chunks.push(parsed);
      }
      continue;
    }

    if (!parsed || typeof parsed !== "object") {
      unparsable += 1;
      continue;
    }
    const obj = parsed as Record<string, unknown>;

    if (Array.isArray(obj.v)) {
      for (const entry of obj.v) {
        if (entry && typeof entry === "object") {
          applyPatchItem(entry as Record<string, unknown>, state);
        }
      }
      continue;
    }

    if ("v" in obj) {
      if (
        typeof obj.v === "string" &&
        (isTextDeltaPath(typeof obj.p === "string" ? obj.p : state.currentPath) ||
          (!("p" in obj) && !("o" in obj) && state.chunks.length > 0))
      ) {
        applyPatchItem(obj, state);
        continue;
      }
      if (typeof obj.p === "string") {
        applyPatchItem(obj, state);
        continue;
      }
      if (obj.v && typeof obj.v === "object" && !Array.isArray(obj.v)) {
        const inner = obj.v as Record<string, unknown>;
        const innerMsg = inner.message as Record<string, unknown> | undefined;
        if (innerMsg) {
          const author = innerMsg.author as Record<string, unknown> | undefined;
          const content = innerMsg.content as Record<string, unknown> | undefined;
          if (
            author?.role === "assistant" &&
            content?.content_type === "text" &&
            Array.isArray(content.parts)
          ) {
            const text = partsToText(content.parts);
            if (text) state.fullSnapshot = text;
          }
        }
      }
      continue;
    }

    const msg = obj.message as Record<string, unknown> | undefined;
    if (msg && typeof msg === "object") {
      const author = msg.author as Record<string, unknown> | undefined;
      const content = msg.content as Record<string, unknown> | undefined;
      if (
        author?.role === "assistant" &&
        content?.content_type === "text" &&
        Array.isArray(content.parts)
      ) {
        const text = partsToText(content.parts);
        if (text) state.fullSnapshot = text;
      }
    }
  }

  if (dataLines === 0) {
    return Except_error({ type: "no-data-lines" });
  }
  if (unparsable === dataLines) {
    return Except_error({ type: "all-lines-unparsable", dataLines });
  }

  const deltaCombined = state.chunks.join("");
  const answer =
    deltaCombined.length >= state.fullSnapshot.length ? deltaCombined : state.fullSnapshot;
  return Except_ok(answer);
}

export function parseChatGptRequestTurns(payload: unknown): ExtractedTurn[] {
  if (!payload || typeof payload !== "object") return [];
  const obj = payload as Record<string, unknown>;
  if (!Array.isArray(obj.messages)) return [];

  const turns: ExtractedTurn[] = [];
  for (let i = 0; i < obj.messages.length; i += 1) {
    const msg = obj.messages[i] as Record<string, unknown> | undefined;
    if (!msg) continue;
    const author = msg.author as Record<string, unknown> | undefined;
    const role = author?.role;
    if (role !== "user") continue;

    const content = msg.content as Record<string, unknown> | undefined;
    const parts = Array.isArray(content?.parts) ? content.parts : [];
    const text = partsToText(parts, "\n").trim();
    if (text) {
      turns.push({
        id: typeof msg.id === "string" ? msg.id : `cgpt_user_${Date.now()}_${i}`,
        type: "user",
        status: "completed",
        userContent: text,
        codeBlocks: [],
      });
    }
  }
  return turns;
}
