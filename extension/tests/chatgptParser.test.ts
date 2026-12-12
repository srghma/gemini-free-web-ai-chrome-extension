import { describe, expect, it } from "bun:test";
import {
  parseChatGptSse,
  parseChatGptRequestTurns,
} from "../src/providers/chatgpt/networkParser";

describe("ChatGPT SSE & Request Parser", () => {
  it("extracts delta-v1 SSE patches into full text", () => {
    const sse = [
      'data: {"p":"/message/content/parts/0","o":"append","v":"Hello"}',
      'data: {"v":" world!"}',
      'data: {"p":"/message/metadata","o":"replace","v":{"is_complete":true}}',
      "data: [DONE]",
    ].join("\n");
    expect(parseChatGptSse(sse)).toEqual({ t: "ok", v: "Hello world!" });
  });

  it("extracts classic snapshot message format", () => {
    const sse = [
      'data: {"message":{"author":{"role":"assistant"},"content":{"content_type":"text","parts":["Answer: 42"]}}}',
      "data: [DONE]",
    ].join("\n");
    expect(parseChatGptSse(sse)).toEqual({ t: "ok", v: "Answer: 42" });
  });

  it("extracts object-shaped parts (type/text) in snapshot", () => {
    const sse = [
      'data: {"message":{"author":{"role":"assistant"},"content":{"content_type":"text","parts":[{"type":"text","text":"Answer: 42"}]}}}',
      "data: [DONE]",
    ].join("\n");
    expect(parseChatGptSse(sse)).toEqual({ t: "ok", v: "Answer: 42" });
  });

  it("ignores o:add user message, keeps append answer (new stream shape)", () => {
    const sse = [
      'event: delta_encoding',
      'data: "v1"',
      'event: delta',
      'data: {"p":"","o":"add","v":{"message":{"id":"m1","author":{"role":"user"},"content":{"content_type":"text","parts":["hello"]}}}}',
      'event: delta',
      'data: {"p":"/message/content/parts/0","o":"append","v":"Hi"}',
      'event: delta',
      'data: {"p":"/message/content/parts/0","o":"append","v":" there"}',
      "data: [DONE]",
    ].join("\n");
    expect(parseChatGptSse(sse)).toEqual({ t: "ok", v: "Hi there" });
  });

  it("parses user prompt from request payload", () => {
    const turns = parseChatGptRequestTurns({
      messages: [
        {
          id: "m1",
          author: { role: "user" },
          content: { parts: ["hello chatgpt"] },
        },
      ],
    });
    expect(turns).toHaveLength(1);
    expect(turns[0]?.userContent).toBe("hello chatgpt");
  });

  it("returns typed errors for empty/unparsable SSE (Except)", () => {
    expect(parseChatGptSse("")).toEqual({ t: "error", error: { type: "empty-input" } });
    expect(parseChatGptSse("nothing here")).toEqual({
      t: "error",
      error: { type: "no-data-lines" },
    });
    const bad = "data: nope\ndata: alsomaybe";
    const res = parseChatGptSse(bad);
    expect(res.t).toBe("error");
    if (res.t === "error") {
      expect(res.error.type).toBe("all-lines-unparsable");
    }
  });
});
