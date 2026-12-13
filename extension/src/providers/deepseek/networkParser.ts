import { type Except, Except_error, Except_ok } from "@core/types";
import type { ExtractedTurn } from "../../types";
import { OpenAiSseToolCallAccumulator } from "../shared/openaiSseTools";

function isResponseContentPath(
  path: string,
  fragmentTypes: Map<string, string>,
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
    // DeepSeek streams deltas with a *relative* fragment index: -1 is the last
    // fragment (-2 the one before it, ...). Resolve it against the last known
    // fragment position so THINK deltas are skipped. Before any fragments
    // snapshot has been seen we cannot know the type, so treat as content.
    if (lastFragmentIndex < 0) return true;
    idx = lastFragmentIndex + idx + 1;
  }
  const fType = fragmentTypes.get(String(idx));
  return fType !== "THINK";
}

// DeepSeek streams delta patches over SSE. Failure modes are modelled as a
// tagged union (see PLAN.md "No exceptions for control flow"). A well-formed
// stream with no answer text is `Except_ok("")` — legitimate intermediate.

export type DeepSeekParseError =
  | { type: "empty-input" }
  | { type: "no-data-lines" }
  | { type: "all-lines-unparsable"; dataLines: number };

export function parseDeepSeekSse(raw: string): Except<DeepSeekParseError, string> {
  if (!raw || raw.trim().length === 0) {
    return Except_error({ type: "empty-input" });
  }

  let currentPath = "";
  let lastFragmentIndex = -1;
  const fragmentTypes = new Map<string, string>();
  const chunks: string[] = [];
  const toolAcc = new OpenAiSseToolCallAccumulator();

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

    if (!parsed || typeof parsed !== "object") {
      unparsable += 1;
      continue;
    }
    const obj = parsed as Record<string, unknown>;

    if (Array.isArray(obj.choices)) {
      const first = obj.choices[0] as Record<string, unknown> | undefined;
      const delta = first?.delta as Record<string, unknown> | undefined;
      if (delta) toolAcc.feedDelta(delta);
      if (typeof delta?.content === "string") {
        chunks.push(delta.content);
      }
      continue;
    }

    if (typeof obj.p === "string") {
      currentPath = obj.p;
    }

    if (
      (currentPath === "response/fragments" || currentPath === "/response/fragments") &&
      Array.isArray(obj.v)
    ) {
      lastFragmentIndex = obj.v.length - 1;
      obj.v.forEach((frag, idx) => {
        if (frag && typeof frag === "object") {
          const f = frag as Record<string, unknown>;
          if (typeof f.type === "string") {
            fragmentTypes.set(String(idx), f.type);
          }
          if (f.type !== "THINK" && typeof f.content === "string" && f.content) {
            chunks.push(f.content);
          }
        }
      });
      continue;
    }

    if (obj.v && typeof obj.v === "object" && !Array.isArray(obj.v)) {
      const vObj = obj.v as Record<string, unknown>;
      const resp = vObj.response as Record<string, unknown> | undefined;
      if (resp && Array.isArray(resp.fragments)) {
        lastFragmentIndex = resp.fragments.length - 1;
        resp.fragments.forEach((frag, idx) => {
          if (frag && typeof frag === "object") {
            const f = frag as Record<string, unknown>;
            if (typeof f.type === "string") {
              fragmentTypes.set(String(idx), f.type);
            }
            if (f.type !== "THINK" && typeof f.content === "string" && f.content) {
              chunks.push(f.content);
            }
          }
        });
      }
      continue;
    }

    if (typeof obj.v === "string") {
      const pathToCheck = typeof obj.p === "string" ? obj.p : currentPath;
      if (isResponseContentPath(pathToCheck, fragmentTypes, lastFragmentIndex)) {
        const op = typeof obj.o === "string" ? obj.o.toUpperCase() : "APPEND";
        if (op === "SET" && chunks.length > 0 && typeof obj.p === "string") {
          chunks.length = 0;
        }
        chunks.push(obj.v);
      }
    }
  }

  if (dataLines === 0) {
    return Except_error({ type: "no-data-lines" });
  }
  if (unparsable === dataLines) {
    return Except_error({ type: "all-lines-unparsable", dataLines });
  }
  const text = chunks.join("");
  return Except_ok(text + toolAcc.formatFence(text.length > 0));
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
