import { describe, expect, it } from "bun:test";
import { cleanBannerLangToken } from "../src/providers/deepseek/index";
import {
  parseDeepSeekSse,
  parseDeepSeekRequestTurns,
} from "../src/providers/deepseek/networkParser";

describe("DeepSeek SSE & Request Parser", () => {
  it("extracts response/content and skips thinking_content", () => {
    const sse = [
      'data: {"p":"response/thinking_content","o":"APPEND","v":"hmm..."}',
      'data: {"p":"response/content","o":"APPEND","v":"Hello "}',
      'data: {"v":"DeepSeek!"}',
      "data: [DONE]",
    ].join("\n");
    expect(parseDeepSeekSse(sse)).toEqual({ t: "ok", v: "Hello DeepSeek!" });
  });

  it("extracts response fragments while ignoring THINK fragments", () => {
    const sse = [
      'data: {"p":"response/fragments","o":"APPEND","v":[{"id":1,"type":"THINK","content":"internal"},{"id":2,"type":"RESPONSE","content":"Final "}]}',
      'data: {"p":"response/fragments/1/content","o":"APPEND","v":"output"}',
      "data: [DONE]",
    ].join("\n");
    expect(parseDeepSeekSse(sse)).toEqual({ t: "ok", v: "Final output" });
  });

  it("skips THINK deltas streamed with relative -1 fragment index", () => {
    const sse = [
      'data: {"v":{"response":{"fragments":[{"id":2,"type":"THINK","content":"The"}]}}}',
      'data: {"p":"response/fragments/-1/content","o":"APPEND","v":" user"}',
      'data: {"v":" thinks"}',
      'data: {"p":"response/fragments","v":[{"id":2,"type":"THINK","content":"The user thinks"},{"id":3,"type":"RESPONSE","content":"Hi"}]}',
      'data: {"p":"response/fragments/-1/content","o":"APPEND","v":"!"}',
      'data: {"v":" How can I help?"}',
      "data: [DONE]",
    ].join("\n");
    expect(parseDeepSeekSse(sse)).toEqual({ t: "ok", v: "Hi! How can I help?" });
  });

  it("parses user prompt from DeepSeek request payload", () => {
    const turns = parseDeepSeekRequestTurns({ prompt: "run ls" });
    expect(turns).toHaveLength(1);
    expect(turns[0]?.userContent).toBe("run ls");
  });

  it("strips concatenated UI button labels from code block banner tokens", () => {
    expect(cleanBannerLangToken("pycopiardescargar")).toBe("py");
    expect(cleanBannerLangToken("python copy download")).toBe("python");
    expect(cleanBannerLangToken("copiardescargar")).toBe("");
    expect(cleanBannerLangToken("text")).toBe("");
  });

  it("returns typed errors for empty/unparsable SSE (Except)", () => {
    expect(parseDeepSeekSse("")).toEqual({ t: "error", error: { type: "empty-input" } });
    expect(parseDeepSeekSse("no data")).toEqual({
      t: "error",
      error: { type: "no-data-lines" },
    });
    const bad = "data: nope\ndata: alsomaybe";
    const res = parseDeepSeekSse(bad);
    expect(res.t).toBe("error");
    if (res.t === "error") {
      expect(res.error.type).toBe("all-lines-unparsable");
    }
  });

  it("accumulates OpenAI-style choices delta.tool_calls into a fenced tool_calls block", () => {
    const sse = [
      'data: {"choices":[{"delta":{"tool_calls":[{"index":0,"id":"c2","type":"function","function":{"name":"python","arguments":"{\\"code\\":\\"print(1)\\"}"}}]}}]}',
      "data: [DONE]",
    ].join("\n");
    const res = parseDeepSeekSse(sse);
    expect(res.t).toBe("ok");
    if (res.t === "ok") {
      expect(res.v).toContain("```tool_calls");
      expect(res.v).toContain('"name":"python"');
    }
  });
});
