import type { ExtractedTurn } from "./types";

const MAX_SUMMARY_TURNS = 50;

export const recordDiagnostic = (type: string, detail: unknown): void => {
  if (typeof window === "undefined") return;
  window.dispatchEvent(
    new CustomEvent("bridge_diagnostic", {
      detail: JSON.stringify({ source: "content-script", type, detail }),
    })
  );
};

export const turnText = (turn: ExtractedTurn): string =>
  [turn.userContent, turn.thinkingContent, turn.chatContent]
    .filter((text): text is string => typeof text === "string" && text.trim().length > 0)
    .join("\n")
    .trim()
    .replace(/\s+/g, " ");

export const hashText = (text: string): string => {
  let hash = 0x811c9dc5;
  for (let i = 0; i < text.length; i += 1) {
    hash ^= text.charCodeAt(i);
    hash = Math.imul(hash, 0x01000193);
  }
  return (hash >>> 0).toString(16).padStart(8, "0");
};

export const duplicateTurnIds = (turns: readonly { id: string }[]): string[] => {
  const seen = new Set<string>();
  const reported = new Set<string>();
  const result: string[] = [];
  for (const turn of turns) {
    if (seen.has(turn.id)) {
      if (!reported.has(turn.id)) {
        reported.add(turn.id);
        result.push(turn.id);
      }
    } else {
      seen.add(turn.id);
    }
  }
  return result;
};

export const summarizeTurns = (turns: readonly ExtractedTurn[]) =>
  turns.slice(0, MAX_SUMMARY_TURNS).map((turn) => {
    const text = turnText(turn);
    return {
      id: turn.id,
      idHash: hashText(turn.id),
      textLength: text.length,
      textHash: hashText(text),
      type: turn.type,
      status: turn.status,
      codeBlockCount: turn.codeBlocks.length,
    };
  });

export const recordTurnSnapshot = (
  source: string,
  turns: readonly ExtractedTurn[],
  detail: Record<string, unknown> = {}
): void => {
  const summary = summarizeTurns(turns);
  recordDiagnostic("turn_snapshot", {
    ...detail,
    source,
    turnCount: turns.length,
    duplicateIds: duplicateTurnIds(turns),
    turns: summary,
    truncated: turns.length > summary.length,
  });
};
