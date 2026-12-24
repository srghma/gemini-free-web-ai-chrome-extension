import type { ExtractedTurn, PreferenceVoteData } from "../types";

const turnText = (turn: ExtractedTurn): string =>
  [turn.userContent, turn.thinkingContent, turn.chatContent]
    .filter((text): text is string => typeof text === "string" && text.trim().length > 0)
    .join("\n")
    .trim()
    .replace(/\s+/g, " ");

const turnKey = (turn: ExtractedTurn): string => `${turn.type}\u0000${turnText(turn)}`;

export const mergeHydratedTurns = (
  domTurns: readonly ExtractedTurn[],
  networkTurns: readonly ExtractedTurn[]
): ExtractedTurn[] => {
  const remaining = new Map<string, number>();
  const seenIds = new Set<string>();

  for (const turn of domTurns) {
    seenIds.add(turn.id);
    const key = turnKey(turn);
    remaining.set(key, (remaining.get(key) ?? 0) + 1);
  }

  const kept: ExtractedTurn[] = [];
  for (const turn of networkTurns) {
    if (seenIds.has(turn.id)) continue;
    const key = turnKey(turn);
    const duplicateCount = remaining.get(key) ?? 0;
    if (duplicateCount > 0) {
      remaining.set(key, duplicateCount - 1);
      continue;
    }
    seenIds.add(turn.id);
    kept.push(turn);
  }

  return [...domTurns, ...kept];
};

export const findLastAiTurn = (turns: readonly ExtractedTurn[]): ExtractedTurn | undefined => {
  for (let i = turns.length - 1; i >= 0; i--) {
    const turn = turns[i];
    if (turn?.type === "ai_chat") return turn;
  }
  return undefined;
};

export const createAiTurn = (
  text: string,
  status: "streaming" | "completed" = "completed"
): ExtractedTurn => ({
  id: `local_ai_${crypto.randomUUID()}`,
  type: "ai_chat",
  status,
  chatContent: text,
  codeBlocks: [],
});

export const createPreferenceVote = (candidates: string[]): PreferenceVoteData => ({
  question: "Which response do you prefer?",
  options: candidates.map((text, idx) => ({
    index: idx,
    side: idx === 1 ? ("right" as const) : ("left" as const),
    text,
  })),
  hasSubmitButton: true,
  isSubmitDisabled: false,
});
