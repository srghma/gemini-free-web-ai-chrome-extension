import { describe, expect, it } from "bun:test";
import {
  extractQwenTextFromSse,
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
    expect(extractQwenTextFromSse(sse)).toBe("Hi there! How can I help you");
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
});
