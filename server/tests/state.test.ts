import { afterEach, describe, expect, it } from "bun:test";
import { bridgeState, editTabTurn, getOrCreateTab, mergeTabTurns } from "../src/lib/server/state";

describe("Server Tab State Editing", () => {
  afterEach(() => {
    bridgeState.tabs.clear();
  });

  it("edits a turn's markdown, re-extracts codeBlocks, and preserves edits across mergeTabTurns", () => {
    const tab = getOrCreateTab("tab-edit");
    mergeTabTurns(tab, [
      {
        id: "t1",
        type: "ai_chat",
        status: "completed",
        chatContent: "```bash\necho old\n```",
        codeBlocks: [{ language: "bash", code: "echo old" }],
      },
    ]);

    expect(editTabTurn(tab, "t1", "```python\nprint(42)\n```")).toBe(true);
    expect(tab.turns[0]?.chatContent).toBe("```python\nprint(42)\n```");
    expect(tab.turns[0]?.codeBlocks).toEqual([{ language: "python", code: "print(42)" }]);

    // Subsequent browser sync must not overwrite the user's edited turn.
    mergeTabTurns(tab, [
      {
        id: "t1",
        type: "ai_chat",
        status: "completed",
        chatContent: "```bash\necho old\n```",
        codeBlocks: [{ language: "bash", code: "echo old" }],
      },
    ]);
    expect(tab.turns[0]?.chatContent).toBe("```python\nprint(42)\n```");
    expect(tab.turns[0]?.codeBlocks).toEqual([{ language: "python", code: "print(42)" }]);
    expect(editTabTurn(tab, "missing", "x")).toBe(false);
  });
});
