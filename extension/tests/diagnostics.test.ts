import { describe, expect, it } from "bun:test";
import {
  duplicateTurnIds,
  hashText,
  summarizeTurns,
  turnText,
} from "../src/diagnostics";
import type { ExtractedTurn } from "../src/types";

const aiTurn = (id: string, text: string): ExtractedTurn => ({
  id,
  type: "ai_chat",
  status: "completed",
  chatContent: text,
  codeBlocks: [],
});

describe("turn diagnostics", () => {
  it("reports each duplicated ID once in encounter order", () => {
    expect(
      duplicateTurnIds([{ id: "a" }, { id: "b" }, { id: "a" }, { id: "b" }, { id: "a" }])
    ).toEqual(["a", "b"]);
    expect(duplicateTurnIds([{ id: "a" }, { id: "b" }])).toEqual([]);
  });

  it("hashes normalized turn text without retaining raw content in summaries", () => {
    const turn = aiTurn("a", "  hello\n world  ");
    const [summary] = summarizeTurns([turn]);

    expect(turnText(turn)).toBe("hello world");
    expect(summary?.textHash).toBe(hashText("hello world"));
    expect(summary).not.toHaveProperty("text");
    expect(summary?.textLength).toBe("hello world".length);
  });

  it("bounds diagnostic snapshots", () => {
    const turns = Array.from({ length: 60 }, (_, index) => aiTurn(String(index), "text"));
    expect(summarizeTurns(turns)).toHaveLength(50);
  });
});
