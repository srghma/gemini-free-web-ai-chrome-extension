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

  it("preserves initial parts in assistant v.message snapshot before append patches (real v1 stream)", () => {
    const sse = [
      'event: delta_encoding',
      'data: "v1"',
      'event: delta',
      'data: {"p":"","o":"add","v":{"message":{"id":"u1","author":{"role":"user"},"content":{"content_type":"text","parts":["hi"]}}}}',
      'event: delta',
      'data: {"v":{"message":{"id":"a0","author":{"role":"assistant"},"content":{"content_type":"model_editable_context","model_set_context":""},"metadata":{"is_visually_hidden_from_conversation":true}}}}',
      'event: delta',
      'data: {"v":{"message":{"id":"a1","author":{"role":"assistant"},"content":{"content_type":"text","parts":["Hi"]},"status":"in_progress"},"channel":"final"}}',
      'event: delta',
      'data: {"o":"patch","v":[{"p":"/message/content/parts/0","o":"append","v":"! 👋 What are we working on today?"},{"p":"/message/metadata/model_dil_v2/fallbackMarkdown","o":"append","v":"\\\\!"}]}',
      'event: delta',
      'data: {"v":[{"p":"/message/status","o":"replace","v":"finished_successfully"},{"p":"/message/end_turn","o":"replace","v":true}]}',
      'data: {"type":"message_stream_complete"}',
      "data: [DONE]",
    ].join("\n");
    expect(parseChatGptSse(sse)).toEqual({
      t: "ok",
      v: "Hi! 👋 What are we working on today?",
    });
  });

  it("ignores known metadata remove patches in batched deltas", () => {
    const sse = [
      'data: {"v":{"message":{"id":"a1","author":{"role":"assistant"},"content":{"content_type":"text","parts":["Hi"]}}}}',
      'event: delta',
      'data: {"v":[{"p":"/message/content/parts/0","o":"append","v":" there"},{"p":"/message/metadata/model_dil_v2/code","o":"replace","v":"DIL.render(__dil.js)"},{"p":"/message/metadata/model_dil_v2/recoveryDiagnostics","o":"remove"}]}',
      "data: [DONE]",
    ].join("\n");
    expect(parseChatGptSse(sse)).toEqual({ t: "ok", v: "Hi there" });
  });

  it("errors loudly on unhandled remove patch instead of silently ignoring", () => {
    const sse = [
      'data: {"v":{"message":{"id":"a1","author":{"role":"assistant"},"content":{"content_type":"text","parts":["Hi"]}}}}',
      'data: {"p":"/message/content/parts/0","o":"remove","v":null}',
      "data: [DONE]",
    ].join("\n");
    const res = parseChatGptSse(sse);
    expect(res.t).toBe("error");
    if (res.t === "error") {
      expect(res.error.type).toBe("unparsable-event");
    }
  });

  it("handles /message/content/text append for internal code messages without error", () => {
    const sse = [
      'data: {"v":{"message":{"id":"code1","author":{"role":"assistant"},"content":{"content_type":"code","text":""}}}}',
      'event: delta',
      'data: {"p":"/message/content/text","o":"append","v":"from pathlib import Path\\n"}',
      'data: {"v":"print(1)"}',
      'data: {"v":{"message":{"id":"a1","author":{"role":"assistant"},"content":{"content_type":"text","parts":["Done"]}}}}',
      "data: [DONE]",
    ].join("\n");
    expect(parseChatGptSse(sse)).toEqual({ t: "ok", v: "Done" });
  });

  it("ignores streaming_parent_patch metadata after assistant content", () => {
    const sse = [
      'data: {"v":{"message":{"id":"a1","author":{"role":"assistant"},"content":{"content_type":"text","parts":["Answer"]}}}}',
      'data: {"type":"streaming_parent_patch","conversation_id":"c1","logical_answer_id":"a1","revision":1,"updates":[{"message_id":"a1","streaming_parent_id":"p1"}]}',
      'data: {"type":"message_stream_complete"}',
      "data: [DONE]",
    ].join("\n");
    expect(parseChatGptSse(sse)).toEqual({ t: "ok", v: "Answer" });
  });

  it("ignores ChatGPT UI-only beacon and feedback metadata", () => {
    const sse = [
      'data: {"v":{"message":{"id":"a1","author":{"role":"assistant"},"content":{"content_type":"text","parts":["Answer"]}}}}',
      'data: {"type":"beacon_ui_response","beacon_id":"plus_thinking_high_intent_banner"}',
      'data: {"type":"user_signal_metadata","conversation_id":"c1","entry":{"name":"personality_rating"}}',
      "data: [DONE]",
    ].join("\n");
    expect(parseChatGptSse(sse)).toEqual({ t: "ok", v: "Answer" });
  });

  it("ignores /message/content/thoughts append patches with array payloads", () => {
    const sse = [
      'event: delta',
      'data: {"v":{"message":{"id":"t1","author":{"role":"assistant"},"content":{"content_type":"thoughts","thoughts":[]}}}}',
      'event: delta',
      'data: {"p":"/message/content/thoughts","o":"append","v":[{"summary":"Thinking","content":"Details","chunks":[],"finished":true}]}',
      'event: delta',
      'data: {"v":{"message":{"id":"a1","author":{"role":"assistant"},"content":{"content_type":"text","parts":["Final"]}}}}',
      "data: [DONE]",
    ].join("\n");
    expect(parseChatGptSse(sse)).toEqual({ t: "ok", v: "Final" });
  });
});
