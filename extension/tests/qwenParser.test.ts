import { describe, expect, it } from "bun:test";
import {
  parseQwenSse,
  parseQwenRequestTurns,
} from "../src/providers/qwen/networkParser";

describe("Qwen SSE & Request Parser", () => {
  it("keeps only answer-phase deltas and drops thinking_summary", () => {
    const sse = [
      'data: {"response.created":{"chat_id":"c1","response_id":"r1"}}',
      'data: {"choices":[{"delta":{"role":"assistant","content":"","phase":"thinking_summary","extra":{"summary_thought":{"content":["reasoning here"]}}},"status":"typing"}]}',
      'data: {"choices":[{"delta":{"role":"assistant","content":"Hi there","phase":"answer","status":"typing"}}]}',
      'data: {"choices":[{"delta":{"content":"! How","phase":"answer","status":"typing"}}]}',
      'data: {"choices":[{"delta":{"content":" can I help you","phase":"answer","status":"typing"}}]}',
      'data: {"choices":[{"delta":{"content":"","role":"assistant","status":"finished","phase":"answer"}}]}',
      "data: [DONE]",
    ].join("\n");
    expect(parseQwenSse(sse)).toEqual({ t: "ok", v: "Hi there! How can I help you" });
  });

  it("extracts user prompt from messages[]", () => {
    const turns = parseQwenRequestTurns({
      messages: [
        { role: "system", content: "sys" },
        { role: "user", content: "run ls", fid: "u1" },
      ],
    });
    expect(turns).toHaveLength(1);
    expect(turns[0]?.userContent).toBe("run ls");
    expect(turns[0]?.id).toBe("u1");
  });

  it("returns a typed error for empty/unparsable streams (Except)", () => {
    expect(parseQwenSse("")).toEqual({ t: "error", error: { type: "empty-input" } });
    expect(parseQwenSse("no data here")).toEqual({
      t: "error",
      error: { type: "no-data-lines" },
    });
    const bad = "data: not-json\ndata: also-bad";
    const res = parseQwenSse(bad);
    expect(res.t).toBe("error");
    if (res.t === "error") {
      expect(res.error.type).toBe("all-lines-unparsable");
    }
  });
});
