import { describe, expect, it } from "bun:test";
import {
  ensureUniqueTurnIds,
  mergeHydratedTurns,
  reconcileHydratedTurns,
} from "../src/content/turns";
import type { ExtractedTurn } from "../src/types";

const aiTurn = (id: string, text: string): ExtractedTurn => ({
  id,
  type: "ai_chat",
  status: "completed",
  chatContent: text,
  codeBlocks: [],
});

const userTurn = (id: string, text: string): ExtractedTurn => ({
  id,
  type: "user",
  status: "completed",
  userContent: text,
  codeBlocks: [],
});

describe("turn identity", () => {
  it("preserves every turn and assigns unique IDs to collisions", () => {
    const turns = [
      aiTurn("ds_dom_0", "first"),
      aiTurn("ds_dom_0", "duplicate"),
      aiTurn("ds_dom_1", "other"),
    ];

    const result = ensureUniqueTurnIds(turns);

    expect(result.map((turn) => turn.id)).toEqual(["ds_dom_0", "ds_dom_0_1", "ds_dom_1"]);
    expect(result.map((turn) => turn.chatContent)).toEqual(["first", "duplicate", "other"]);
  });

  it("does not take an existing reserved ID when suffixing", () => {
    const result = ensureUniqueTurnIds([
      aiTurn("a", "first"),
      aiTurn("a", "duplicate"),
      aiTurn("a_1", "original"),
    ]);

    expect(result.map((turn) => turn.id)).toEqual(["a", "a_2", "a_1"]);
  });

  it("returns unique IDs when a hydrated snapshot contains duplicates", () => {
    const result = mergeHydratedTurns(
      [aiTurn("ds_dom_0", "DOM"), aiTurn("ds_dom_0", "duplicate")],
      [aiTurn("ds_dom_0", "old"), aiTurn("net_turn_1", "network")]
    );

    expect(result.map((turn) => turn.id)).toEqual(["ds_dom_0", "ds_dom_0_1", "net_turn_1"]);
  });

  it("does not resolve duplicate previous IDs by array position", () => {
    const result = reconcileHydratedTurns(
      [aiTurn("dup", "second")],
      [aiTurn("dup", "first"), aiTurn("dup", "second")],
      { previousDomIds: new Set(["dup"]) }
    );

    expect(result.turns.map((turn) => turn.chatContent)).toEqual(["first", "second"]);
    expect(new Set(result.turns.map((turn) => turn.id)).size).toBe(2);
  });

  it("continues to remove network turns already represented by the DOM", () => {
    const result = mergeHydratedTurns(
      [aiTurn("ds_dom_0", "same")],
      [aiTurn("local_ai_1", "same"), aiTurn("net_turn_1", "new")]
    );

    expect(result.map((turn) => turn.id)).toEqual(["ds_dom_0", "net_turn_1"]);
  });
});

describe("virtualized hydration", () => {
  it("retains offscreen DOM turns in their previous order", () => {
    const previous = [
      aiTurn("ds_dom_0", "A"),
      aiTurn("ds_dom_1", "B"),
      aiTurn("ds_dom_2", "C"),
    ];
    const result = reconcileHydratedTurns(
      [aiTurn("ds_dom_1", "B"), aiTurn("ds_dom_2", "C"), aiTurn("ds_dom_3", "D")],
      previous,
      { previousDomIds: new Set(["ds_dom_0", "ds_dom_1", "ds_dom_2"]) }
    );

    expect(result.turns.map((turn) => turn.id)).toEqual([
      "ds_dom_0",
      "ds_dom_1",
      "ds_dom_2",
      "ds_dom_3",
    ]);
    expect(result.domTurnIds).toEqual(new Set(["ds_dom_0", "ds_dom_1", "ds_dom_2", "ds_dom_3"]));
  });

  it("inserts a new DOM turn between matched neighbors", () => {
    const result = reconcileHydratedTurns(
      [aiTurn("ds_dom_1", "B"), aiTurn("ds_dom_new", "new"), aiTurn("ds_dom_2", "C")],
      [aiTurn("ds_dom_0", "A"), aiTurn("ds_dom_1", "B"), aiTurn("ds_dom_2", "C")],
      { previousDomIds: new Set(["ds_dom_0", "ds_dom_1", "ds_dom_2"]) }
    );

    expect(result.turns.map((turn) => turn.id)).toEqual([
      "ds_dom_0",
      "ds_dom_1",
      "ds_dom_new",
      "ds_dom_2",
    ]);
  });

  it("preserves the prior DOM ID when a remounted node has a new fallback ID", () => {
    const result = reconcileHydratedTurns(
      [aiTurn("ds_dom_new_uuid", "same")],
      [aiTurn("ds_dom_0", "same")],
      { previousDomIds: new Set(["ds_dom_0"]) }
    );

    expect(result.turns.map((turn) => turn.id)).toEqual(["ds_dom_0"]);
    expect(result.domTurnIds).toEqual(new Set(["ds_dom_0"]));
  });

  it("retains an ambiguous network turn with the same text as a DOM turn", () => {
    const result = reconcileHydratedTurns(
      [aiTurn("ds_dom_0", "same")],
      [aiTurn("ds_dom_0", "same"), aiTurn("net_turn_1", "same")],
      { previousDomIds: new Set(["ds_dom_0"]) }
    );

    expect(result.turns.map((turn) => turn.id)).toEqual(["ds_dom_0", "net_turn_1"]);
    expect(result.domTurnIds).toEqual(new Set(["ds_dom_0"]));
  });

  it("retains same-text turns when another candidate was already ID-matched", () => {
    const result = reconcileHydratedTurns(
      [aiTurn("domA", "X"), aiTurn("domB_new", "X")],
      [aiTurn("domA", "X"), aiTurn("netB", "X")],
      { previousDomIds: new Set(["domA"]) }
    );

    expect(result.turns.map((turn) => turn.id)).toEqual(["domA", "domB_new", "netB"]);
  });

  it("retains a distinct repeated network turn when only its DOM sibling is visible", () => {
    const result = reconcileHydratedTurns(
      [userTurn("domU1", "same")],
      [userTurn("domU1", "same"), userTurn("netU2", "same")],
      { previousDomIds: new Set(["domU1"]) }
    );

    expect(result.turns.map((turn) => turn.id)).toEqual(["domU1", "netU2"]);
    expect(result.turns.map((turn) => turn.userContent)).toEqual(["same", "same"]);
  });

  it("retains all network turns when repeated text is ambiguous", () => {
    const result = reconcileHydratedTurns(
      [aiTurn("ds_dom_0", "same")],
      [aiTurn("net_turn_1", "same"), aiTurn("net_turn_2", "same")],
      { previousDomIds: new Set() }
    );

    expect(result.turns.map((turn) => turn.id)).toEqual([
      "ds_dom_0",
      "net_turn_1",
      "net_turn_2",
    ]);
    expect(result.domTurnIds).toEqual(new Set(["ds_dom_0"]));
  });
});
