import type { ExtractedTurn } from "../../types";

// Kimi uses Connect-RPC over HTTP with JSON frames prefixed by a 5-byte header:
// byte 0 = flags, bytes 1..5 = big-endian uint32 payload length.
// When intercepted via fetch tee we base64-encode the raw bytes.

function base64ToBytes(b64: string): Uint8Array {
  const bin = atob(b64);
  const out = new Uint8Array(bin.length);
  for (let i = 0; i < bin.length; i += 1) out[i] = bin.charCodeAt(i);
  return out;
}

interface ConnectFrame {
  flags: number;
  json: Record<string, unknown> | null;
}

function* iterConnectFrames(bytes: Uint8Array): Generator<ConnectFrame> {
  let off = 0;
  while (off + 5 <= bytes.length) {
    const flags = bytes[off] ?? 0;
    const b1 = bytes[off + 1] ?? 0;
    const b2 = bytes[off + 2] ?? 0;
    const b3 = bytes[off + 3] ?? 0;
    const b4 = bytes[off + 4] ?? 0;
    const len = ((b1 << 24) | (b2 << 16) | (b3 << 8) | b4) >>> 0;
    const start = off + 5;
    const end = start + len;
    if (end > bytes.length) break;
    let json: Record<string, unknown> | null = null;
    if (!(flags & 0x02)) {
      try {
        const text = new TextDecoder().decode(bytes.subarray(start, end));
        const parsed = JSON.parse(text);
        if (parsed && typeof parsed === "object") {
          json = parsed as Record<string, unknown>;
        }
      } catch {
        // partial / non-JSON frame: ignore
      }
    }
    yield { flags, json };
    off = end;
  }
}

interface BlockTextState {
  lastText: string;
}

function applyJsonEvent(evt: Record<string, unknown>, state: BlockTextState): void {
  const mask = typeof evt.mask === "string" ? evt.mask : "";
  const op = typeof evt.op === "string" ? evt.op.toLowerCase() : "";
  const value = evt.v;
  if (typeof value !== "string") return;

  if (mask === "block.text.content") {
    if (op === "set") state.lastText = value;
    else if (op === "append") state.lastText += value;
    return;
  }
  if (mask === "block.text" && op === "set") {
    state.lastText = value;
  }
}

export function extractKimiTextFromConnectStream(base64: string): string {
  if (!base64) return "";
  const bytes = base64ToBytes(base64);
  const state: BlockTextState = { lastText: "" };
  for (const frame of iterConnectFrames(bytes)) {
    if (frame.json) applyJsonEvent(frame.json, state);
  }
  return state.lastText;
}

export function parseKimiRequestTurns(payload: unknown): ExtractedTurn[] {
  if (!payload || typeof payload !== "object") return [];
  const obj = payload as Record<string, unknown>;
  const prompt =
    typeof obj.prompt === "string"
      ? obj.prompt.trim()
      : typeof obj.text === "string"
        ? obj.text.trim()
        : "";
  if (!prompt) return [];
  return [
    {
      id: `kimi_user_${Date.now()}`,
      type: "user",
      status: "completed",
      userContent: prompt,
      codeBlocks: [],
    },
  ];
}
