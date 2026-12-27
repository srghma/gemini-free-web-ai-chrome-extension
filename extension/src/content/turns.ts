import { recordTurnSnapshot, turnText } from "../diagnostics";
import type { ExtractedTurn, PreferenceVoteData } from "../types";

const turnKey = (turn: ExtractedTurn): string => `${turn.type}\u0000${turnText(turn)}`;

/** Preserve every turn while giving collisions deterministic, unique IDs. */
export const ensureUniqueTurnIds = (turns: readonly ExtractedTurn[]): ExtractedTurn[] => {
  const reservedIds = new Set(turns.map((turn) => turn.id));
  const usedIds = new Set<string>();

  return turns.map((turn) => {
    let id = turn.id;
    let suffix = 1;
    while (usedIds.has(id) || (id !== turn.id && reservedIds.has(id))) {
      id = `${turn.id}_${suffix}`;
      suffix += 1;
    }
    usedIds.add(id);
    return id === turn.id ? turn : { ...turn, id };
  });
};

export interface HydratedTurnMergeOptions {
  previousDomIds?: ReadonlySet<string>;
}

export interface HydratedTurnMergeResult {
  turns: ExtractedTurn[];
  domTurnIds: Set<string>;
}

interface MergeEntry {
  turn: ExtractedTurn;
  dom: boolean;
}

export const reconcileHydratedTurns = (
  domTurns: readonly ExtractedTurn[],
  networkTurns: readonly ExtractedTurn[],
  options: HydratedTurnMergeOptions = {}
): HydratedTurnMergeResult => {
  recordTurnSnapshot("hydration_dom_input", domTurns);
  recordTurnSnapshot("hydration_network_input", networkTurns);

  const currentDom = ensureUniqueTurnIds(domTurns);
  const previous = networkTurns;
  const previousIds = new Set(previous.map((turn) => turn.id));
  const inferredDomIds = new Set(
    currentDom.filter((turn) => previousIds.has(turn.id)).map((turn) => turn.id)
  );
  const previousDomIds = options.previousDomIds ?? inferredDomIds;

  const previousById = new Map<string, number[]>();
  const previousByKey = new Map<string, number[]>();
  for (const [index, turn] of previous.entries()) {
    const idIndices = previousById.get(turn.id) ?? [];
    idIndices.push(index);
    previousById.set(turn.id, idIndices);

    const key = turnKey(turn);
    const keyIndices = previousByKey.get(key) ?? [];
    keyIndices.push(index);
    previousByKey.set(key, keyIndices);
  }

  const domToPrevious: (number | undefined)[] = Array(currentDom.length).fill(undefined);
  const previousToDom: (number | undefined)[] = Array(previous.length).fill(undefined);
  const usedPrevious = new Set<number>();
  const match = (domIndex: number, previousIndex: number): void => {
    domToPrevious[domIndex] = previousIndex;
    previousToDom[previousIndex] = domIndex;
    usedPrevious.add(previousIndex);
  };

  // Stable IDs take precedence over content matching, but a duplicated ID in
  // the previous snapshot is ambiguous and must not be resolved by position.
  for (const [domIndex, domTurn] of currentDom.entries()) {
    const candidates = previousById.get(domTurn.id) ?? [];
    if (candidates.length !== 1) continue;
    const previousIndex = candidates[0];
    if (previousIndex !== undefined && !usedPrevious.has(previousIndex)) {
      match(domIndex, previousIndex);
    }
  }

  const unmatchedDomCountByKey = new Map<string, number>();
  for (const [index, turn] of currentDom.entries()) {
    if (domToPrevious[index] !== undefined) continue;
    const key = turnKey(turn);
    unmatchedDomCountByKey.set(key, (unmatchedDomCountByKey.get(key) ?? 0) + 1);
  }

  // Content is only a fallback for a remounted DOM node. Match it solely when
  // the normalized text has one unmatched DOM turn and one unused previous
  // turn. Repeated or partially matched identical messages are ambiguous and
  // must all be retained rather than risking deletion of a distinct turn.
  for (const [domIndex, domTurn] of currentDom.entries()) {
    if (domToPrevious[domIndex] !== undefined) continue;
    const key = turnKey(domTurn);
    if (unmatchedDomCountByKey.get(key) !== 1) continue;

    const candidates = previousByKey.get(key) ?? [];
    if (candidates.length !== 1) continue;
    const previousIndex = candidates[0];
    if (previousIndex !== undefined && !usedPrevious.has(previousIndex)) {
      match(domIndex, previousIndex);
    }
  }

  const nextMatchedPrevious: (number | undefined)[] = Array(currentDom.length).fill(undefined);
  let nextMatched: number | undefined;
  for (let index = currentDom.length - 1; index >= 0; index -= 1) {
    nextMatchedPrevious[index] = nextMatched;
    const matched = domToPrevious[index];
    if (matched !== undefined) nextMatched = matched;
  }

  const insertBefore = new Map<number, ExtractedTurn[]>();
  const appended: ExtractedTurn[] = [];
  let lastMatchedPrevious: number | undefined;
  const insertUnmatched = (domIndex: number, turn: ExtractedTurn): void => {
    const right = nextMatchedPrevious[domIndex];
    if (right !== undefined && (lastMatchedPrevious === undefined || lastMatchedPrevious < right)) {
      const existing = insertBefore.get(right) ?? [];
      existing.push(turn);
      insertBefore.set(right, existing);
      return;
    }

    if (right === undefined) {
      // New DOM turns belong before trailing network-only turns, while prior
      // DOM turns are retained in their original order for virtualized pages.
      const firstTrailingNetwork = previous.findIndex(
        (previousTurn, index) =>
          index > (lastMatchedPrevious ?? -1) &&
          previousToDom[index] === undefined &&
          !previousDomIds.has(previousTurn.id)
      );
      if (firstTrailingNetwork >= 0) {
        const existing = insertBefore.get(firstTrailingNetwork) ?? [];
        existing.push(turn);
        insertBefore.set(firstTrailingNetwork, existing);
        return;
      }
    }

    appended.push(turn);
  };

  for (const [domIndex, domTurn] of currentDom.entries()) {
    const matched = domToPrevious[domIndex];
    if (matched === undefined) insertUnmatched(domIndex, domTurn);
    else lastMatchedPrevious = matched;
  }

  // Keep every unmatched previous turn. In particular, equal text alone is not
  // proof that a network turn is an alternate representation of a DOM turn.
  const entries: MergeEntry[] = [];
  for (const [previousIndex, previousTurn] of previous.entries()) {
    for (const turn of insertBefore.get(previousIndex) ?? []) entries.push({ turn, dom: true });

    const domIndex = previousToDom[previousIndex];
    if (domIndex !== undefined) {
      const domTurn = currentDom[domIndex];
      if (domTurn !== undefined) {
        const preservePreviousDomId = previousDomIds.has(previousTurn.id);
        entries.push({
          turn: preservePreviousDomId ? { ...domTurn, id: previousTurn.id } : domTurn,
          dom: true,
        });
        continue;
      }
    }

    const isDom = previousDomIds.has(previousTurn.id);
    entries.push({ turn: previousTurn, dom: isDom });
  }
  for (const turn of appended) entries.push({ turn, dom: true });

  const turns = ensureUniqueTurnIds(entries.map((entry) => entry.turn));
  const domTurnIds = new Set<string>();
  turns.forEach((turn, index) => {
    if (entries[index]?.dom) domTurnIds.add(turn.id);
  });
  recordTurnSnapshot("hydration_result", turns, { domTurnCount: domTurnIds.size });
  return { turns, domTurnIds };
};

export const mergeHydratedTurns = (
  domTurns: readonly ExtractedTurn[],
  networkTurns: readonly ExtractedTurn[],
  options: HydratedTurnMergeOptions = {}
): ExtractedTurn[] => reconcileHydratedTurns(domTurns, networkTurns, options).turns;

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
