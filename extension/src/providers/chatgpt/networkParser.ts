import { type Except, Except_error, Except_map, Except_ok } from "@core/types";
import type { ExtractedTurn } from "../../types";
import { foldSseJsonEventsStrict, type SseParseError } from "../shared/sse";

function partsToArray(parts: unknown[]): string[] {
  const out: string[] = [];
  for (const p of parts) {
    if (typeof p === "string") {
      out.push(p);
    } else if (p && typeof p === "object") {
      const o = p as Record<string, unknown>;
      if (typeof o.text === "string") out.push(o.text);
    }
  }
  return out;
}

function partsToText(parts: unknown[], sep = ""): string {
  return partsToArray(parts).join(sep);
}

function normalizePath(path: string | undefined): string {
  if (!path) return "";
  return path.startsWith("/") ? path : `/${path}`;
}

function matchPartIndex(path: string): number | null {
  const m = /^\/message\/content\/parts\/(\d+)$/.exec(path);
  return m ? Number(m[1]) : null;
}

function isKnownIgnoredPatchPath(path: string): boolean {
  return (
    path === "/message/status" ||
    path === "/message/end_turn" ||
    path === "/message/weight" ||
    path === "/message/recipient" ||
    path === "/message/channel" ||
    path === "/message/update_time" ||
    path === "/message/create_time" ||
    path === "/message/content/content_type" ||
    path === "/message/content/thoughts" ||
    path.startsWith("/message/content/thoughts/") ||
    path === "/message/metadata" ||
    path.startsWith("/message/metadata/") ||
    path === "/conversation_id" ||
    path === "/error" ||
    path === "/error_code"
  );
}

const KNOWN_CONTROL_EVENT_TYPES = new Set([
  "resume_conversation_token",
  "message_marker",
  "title_generation",
  "server_ste_metadata",
  "message_stream_complete",
  "conversation_detail_metadata",
  "input_message",
  "system_message",
  "tool_message",
  "conversation_metadata",
  "turn_metadata",
  // UI-only account/product and post-turn feedback metadata; neither changes
  // assistant message content.
  "beacon_ui_response",
  "user_signal_metadata",
  // Newer ChatGPT turns use this to update assistant-message ancestry after
  // the content deltas. It carries no displayable response text.
  "streaming_parent_patch",
]);

interface ChatGptSseState {
  readonly currentPath: string;
  readonly currentOp: string;
  readonly activeMessageId: string | null;
  readonly activeRole: string | null;
  readonly activeContentType: string | null;
  readonly activeHidden: boolean;
  readonly parts: readonly string[];
  readonly completedMessages: readonly string[];
}

function commitActiveParts(state: ChatGptSseState): readonly string[] {
  if (
    (state.activeRole === "assistant" || state.activeRole === null) &&
    !state.activeHidden &&
    (state.activeContentType === "text" || state.activeContentType === null)
  ) {
    const text = state.parts.join("");
    if (text.length > 0) {
      return [...state.completedMessages, text];
    }
  }
  return state.completedMessages;
}

function applyMessageSnapshot(
  state: ChatGptSseState,
  msg: Record<string, unknown>
): ChatGptSseState {
  const msgId = typeof msg.id === "string" ? msg.id : null;
  const author = msg.author as Record<string, unknown> | undefined;
  const role = typeof author?.role === "string" ? author.role : null;
  const content = msg.content as Record<string, unknown> | undefined;
  const contentType = typeof content?.content_type === "string" ? content.content_type : null;
  const metadata = msg.metadata as Record<string, unknown> | undefined;
  const hidden = metadata?.is_visually_hidden_from_conversation === true;

  const isVisibleAssistantText = role === "assistant" && !hidden && contentType === "text";

  if (!isVisibleAssistantText) {
    return {
      ...state,
      activeMessageId: msgId,
      activeRole: role === "user" ? null : role,
      activeContentType: role === "user" ? null : contentType,
      activeHidden: role === "user" ? false : hidden,
      parts: [],
      completedMessages: commitActiveParts(state),
    };
  }

  const completedMessages =
    state.activeMessageId !== null && msgId !== null && state.activeMessageId !== msgId
      ? commitActiveParts(state)
      : state.completedMessages;

  const nextParts = Array.isArray(content?.parts) ? partsToArray(content.parts) : [];

  return {
    ...state,
    activeMessageId: msgId,
    activeRole: role,
    activeContentType: contentType,
    activeHidden: false,
    parts: nextParts,
    completedMessages,
  };
}

function canAcceptTextPatch(state: ChatGptSseState): boolean {
  if (state.activeHidden) return false;
  if (state.activeRole === "system") return false;
  if (state.activeContentType !== null && state.activeContentType !== "text") return false;
  return true;
}

function applyPatchItem(
  state: ChatGptSseState,
  item: Record<string, unknown>
): Except<string, ChatGptSseState> {
  const hasExplicitPath = typeof item.p === "string";
  const currentPath = hasExplicitPath ? normalizePath(item.p as string) : state.currentPath;
  const op = (
    typeof item.o === "string" ? item.o : hasExplicitPath ? "append" : state.currentOp
  ).toLowerCase();
  const val = item.v;

  // Metadata mutations do not affect the displayable response. Other removes
  // still fail loudly so unhandled stream mutations are never silently mangled.
  if (op === "remove") {
    if (isKnownIgnoredPatchPath(currentPath)) {
      return Except_ok({ ...state, currentPath, currentOp: op });
    }
    return Except_error(
      `Unhandled ChatGPT SSE patch op "remove" at path "${currentPath || "(empty)"}": ${JSON.stringify(item)}`
    );
  }

  if (op !== "add" && op !== "append" && op !== "replace" && op !== "set") {
    return Except_error(
      `Unknown ChatGPT SSE patch op "${op}" at path "${currentPath || "(empty)"}": ${JSON.stringify(item)}`
    );
  }

  if (currentPath === "" && op === "add" && val && typeof val === "object" && !Array.isArray(val)) {
    const inner = val as Record<string, unknown>;
    const innerMsg = inner.message as Record<string, unknown> | undefined;
    if (innerMsg && typeof innerMsg === "object") {
      return Except_ok({
        ...applyMessageSnapshot(state, innerMsg),
        currentPath: "",
        currentOp: op,
      });
    }
  }

  const partIdx = matchPartIndex(currentPath);
  if (partIdx !== null) {
    if (!canAcceptTextPatch(state)) {
      return Except_ok({ ...state, currentPath, currentOp: op });
    }

    const nextParts = [...state.parts];
    if (typeof val === "string") {
      const existing = nextParts[partIdx] ?? "";
      nextParts[partIdx] = op === "replace" || op === "set" ? val : existing + val;
      return Except_ok({ ...state, currentPath, currentOp: op, parts: nextParts });
    }
    if (Array.isArray(val)) {
      const joined = partsToText(val);
      const existing = nextParts[partIdx] ?? "";
      nextParts[partIdx] = op === "replace" || op === "set" ? joined : existing + joined;
      return Except_ok({ ...state, currentPath, currentOp: op, parts: nextParts });
    }
    return Except_error(
      `Unexpected value type for "${currentPath}" (op="${op}"): ${JSON.stringify(item)}`
    );
  }

  if (currentPath === "/message/content/text") {
    if (typeof val !== "string") {
      return Except_error(
        `Expected string for "${currentPath}" (op="${op}"): ${JSON.stringify(item)}`
      );
    }
    if (!canAcceptTextPatch(state)) {
      return Except_ok({ ...state, currentPath, currentOp: op });
    }
    const nextParts = [...state.parts];
    const existing = nextParts[0] ?? "";
    nextParts[0] = op === "replace" || op === "set" ? val : existing + val;
    return Except_ok({ ...state, currentPath, currentOp: op, parts: nextParts });
  }

  if (currentPath === "/message/content/parts") {
    if (!Array.isArray(val)) {
      return Except_error(`Expected array for "${currentPath}": ${JSON.stringify(item)}`);
    }
    if (!canAcceptTextPatch(state)) {
      return Except_ok({ ...state, currentPath, currentOp: op });
    }
    const incoming = partsToArray(val);
    const nextParts =
      op === "replace" || op === "set" || op === "add" ? incoming : [...state.parts, ...incoming];
    return Except_ok({ ...state, currentPath, currentOp: op, parts: nextParts });
  }

  if (currentPath === "/message/content" && val && typeof val === "object" && !Array.isArray(val)) {
    const content = val as Record<string, unknown>;
    if (Array.isArray(content.parts)) {
      const nextParts = partsToArray(content.parts);
      return Except_ok({ ...state, currentPath, currentOp: op, parts: nextParts });
    }
  }

  if (isKnownIgnoredPatchPath(currentPath)) {
    return Except_ok({ ...state, currentPath, currentOp: op });
  }

  return Except_error(
    `Unhandled ChatGPT SSE patch path "${currentPath || "(empty)"}" (op="${op}"): ${JSON.stringify(item)}`
  );
}

export type ChatGptParseError = SseParseError;

export function formatChatGptParseError(err: ChatGptParseError): string {
  switch (err.type) {
    case "empty-input":
      return "Empty SSE response";
    case "no-data-lines":
      return "SSE response contained no data lines";
    case "all-lines-unparsable":
      return `All ${err.dataLines} SSE data lines were unparsable`;
    case "unparsable-event":
      return `Line ${err.lineIndex} (event=${err.eventName ?? "none"}): ${err.reason} | raw=${err.rawData}`;
  }
}

function stepChatGptEvent(
  state: ChatGptSseState,
  parsed: unknown,
  eventName: string | null
): Except<string, ChatGptSseState> {
  if (typeof parsed === "string") {
    if (eventName === "delta_encoding") {
      return Except_ok(state);
    }
    const idx = matchPartIndex(state.currentPath);
    if (idx !== null || state.currentPath === "/message/content/text") {
      if (!canAcceptTextPatch(state)) return Except_ok(state);
      const targetIdx = idx ?? 0;
      const nextParts = [...state.parts];
      nextParts[targetIdx] = (nextParts[targetIdx] ?? "") + parsed;
      return Except_ok({ ...state, parts: nextParts });
    }
    return Except_error(
      `Unexpected bare string SSE payload (event=${eventName ?? "none"}, currentPath="${state.currentPath}"): ${JSON.stringify(parsed)}`
    );
  }

  if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) {
    return Except_error(`Unexpected non-object SSE payload: ${JSON.stringify(parsed)}`);
  }

  const obj = parsed as Record<string, unknown>;

  if (
    Array.isArray(obj.v) &&
    (obj.o === "patch" || (typeof obj.p !== "string" && typeof obj.o !== "string"))
  ) {
    let next = state;
    for (const entry of obj.v) {
      if (!entry || typeof entry !== "object" || Array.isArray(entry)) {
        return Except_error(`Unexpected patch array entry: ${JSON.stringify(entry)}`);
      }
      const res = applyPatchItem(next, entry as Record<string, unknown>);
      if (res.t === "error") return res;
      next = res.v;
    }
    return Except_ok(next);
  }

  if ("v" in obj) {
    if (typeof obj.p === "string" || typeof obj.o === "string") {
      return applyPatchItem(state, obj);
    }
    if (
      typeof obj.v === "string" &&
      (matchPartIndex(state.currentPath) !== null || state.currentPath === "/message/content/text")
    ) {
      return applyPatchItem(state, obj);
    }
    if (obj.v && typeof obj.v === "object") {
      const inner = obj.v as Record<string, unknown>;
      const innerMsg = inner.message as Record<string, unknown> | undefined;
      if (innerMsg && typeof innerMsg === "object") {
        return Except_ok(applyMessageSnapshot(state, innerMsg));
      }
    }
    if (isKnownIgnoredPatchPath(state.currentPath)) {
      return Except_ok(state);
    }
    return Except_error(`Unhandled "v" SSE event: ${JSON.stringify(obj)}`);
  }

  const msg = obj.message as Record<string, unknown> | undefined;
  if (msg && typeof msg === "object") {
    return Except_ok(applyMessageSnapshot(state, msg));
  }

  if (typeof obj.type === "string" && KNOWN_CONTROL_EVENT_TYPES.has(obj.type)) {
    return Except_ok(state);
  }

  return Except_error(`Unknown ChatGPT SSE event shape: ${JSON.stringify(obj)}`);
}

export function parseChatGptSse(raw: string): Except<ChatGptParseError, string> {
  return Except_map(
    foldSseJsonEventsStrict<ChatGptSseState>(
      raw,
      () => ({
        currentPath: "",
        currentOp: "append",
        activeMessageId: null,
        activeRole: null,
        activeContentType: null,
        activeHidden: false,
        parts: [],
        completedMessages: [],
      }),
      stepChatGptEvent
    ),
    (s) => commitActiveParts(s).join("\n\n")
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
