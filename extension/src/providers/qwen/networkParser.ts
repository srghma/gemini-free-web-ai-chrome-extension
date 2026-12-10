import type { ExtractedTurn } from "../../types";

// Qwen streams OpenAI-style SSE. Each `data:` line is a JSON object whose
// choices[0].delta carries an incremental token. Verified live schema:
//   delta.phase === "thinking_summary" -> reasoning; real text lives in
//       delta.extra.summary_thought.content (NOT delta.content, which is "")
//   delta.phase === "answer"           -> the reply; delta.content is the
//       incremental answer token to append
//   delta.status === "finished"        -> terminal (no content)
// We keep only the "answer" phase and drop any "thinking*" phase.
export function extractQwenTextFromSse(raw: string): string {
  if (!raw) return "";
  const chunks: string[] = [];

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
    if (!parsed || typeof parsed !== "object") continue;

    const obj = parsed as Record<string, unknown>;
    const choices = obj.choices;
    if (!Array.isArray(choices)) continue;
    const first = choices[0] as Record<string, unknown> | undefined;
    const delta = first?.delta as Record<string, unknown> | undefined;
    if (!delta) continue;

    const phase = typeof delta.phase === "string" ? delta.phase : "";
    if (phase.startsWith("thinking")) continue;

    const content = delta.content;
    if (typeof content === "string" && content) {
      chunks.push(content);
    }
  }

  return chunks.join("");
}

export function parseQwenRequestTurns(payload: unknown): ExtractedTurn[] {
  if (!payload || typeof payload !== "object") return [];
  const obj = payload as Record<string, unknown>;
  const messages = Array.isArray(obj.messages) ? obj.messages : [];
  const turns: ExtractedTurn[] = [];
  for (let i = 0; i < messages.length; i += 1) {
    const msg = messages[i] as Record<string, unknown> | undefined;
    if (!msg) continue;
    if (msg.role !== "user") continue;
    const content = typeof msg.content === "string" ? msg.content.trim() : "";
    if (!content) continue;
    turns.push({
      id: typeof msg.fid === "string" ? msg.fid : `qwen_user_${Date.now()}_${i}`,
      type: "user",
      status: "completed",
      userContent: content,
      codeBlocks: [],
    });
  }
  return turns;
}
