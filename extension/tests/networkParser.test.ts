import { describe, expect, it } from "bun:test";
import {
  extractCandidatesFromClosureResponse,
  extractTextFromClosureResponse,
} from "../src/providers/aistudio/networkParser";

describe("Closure RPC Response Decoder", () => {
  it("extracts text fragments from streaming closure response", () => {
    const sample = `[[[[[[[[null,"1 + 1 = 2"]],"model"]]],null,[4,7,11,null,[[1,4]]],null,null,null,null,"v1_hash"]`;
    const text = extractTextFromClosureResponse(sample);
    expect(text).toBe("1 + 1 = 2");
  });

  it("concatenates multi-chunk stream correctly", () => {
    const sample = `[[[[[[[[null,"Hello! "]],"model"]]],null],[[[[[[null,"How can I help?"]],"model"]]],null]`;
    const text = extractTextFromClosureResponse(sample);
    expect(text).toBe("Hello! How can I help?");
  });

  it("extracts multiple candidates when A/B variants are provided", () => {
    const sampleAB = `[[[[[[[[null,"Option 1 text"]],"model",null,null,0]],null],[[[[[[null,"Option 2 text"]],"model",null,null,1]],null]`;
    const candidates = extractCandidatesFromClosureResponse(sampleAB);
    expect(candidates).toHaveLength(2);
    expect(candidates[0]).toBe("Option 1 text");
    expect(candidates[1]).toBe("Option 2 text");
  });

  it("decodes real captured AI Studio functionCall part[10] into a tool_calls block", () => {
    const realFrame =
      '[[[[[[[[null,null,null,null,null,null,null,null,null,null,["bash",[[["command",[null,null,"echo hello_from_function_call && pwd"]]]],"call_5404898400915471647"],null,null,null,"EvUBCvIB..."]],"model"]]],null,[123,26,164,null,[[1,123]],null,[[1,26]],null,null,15],null,null,null,null,"v1_ChdhS2tl"],[[[[[[null,""]],"model"],1]],null,[123,26,164,null,[[1,123]],null,[[1,26]],null,null,15],null,null,null,null,"v1_ChdhS2tl"],[null,null,null,["1797171561078061",90866994,2634502277]]]]';
    const candidates = extractCandidatesFromClosureResponse(realFrame);
    expect(candidates).toHaveLength(1);
    const out = candidates[0] ?? "";
    expect(out).toContain("```tool_calls");
    const jsonLine = out.split("\n")[1] ?? "";
    const parsed = JSON.parse(jsonLine) as Array<{
      id: string;
      function: { name: string; arguments: string };
    }>;
    expect(parsed).toHaveLength(1);
    expect(parsed[0]?.id).toBe("call_5404898400915471647");
    expect(parsed[0]?.function.name).toBe("bash");
    expect(JSON.parse(parsed[0]?.function.arguments ?? "{}")).toEqual({
      command: "echo hello_from_function_call && pwd",
    });
  });

  it("decodes typed JSPB struct fields (number, bool, list, nested struct, null) in functionCall", () => {
    const frame = JSON.stringify([
      [
        [
          [
            [
              [
                [
                  null,
                  "Calling tool",
                  null,
                  null,
                  null,
                  null,
                  null,
                  null,
                  null,
                  null,
                  [
                    "edit_file",
                    [
                      [
                        ["count", [null, 3]],
                        ["replace_all", [null, null, null, true]],
                        ["tags", [null, null, null, null, null, [[[null, null, "a"], [null, 2]]]]],
                        ["meta", [null, null, null, null, [[["empty", [0]]]]]],
                      ],
                    ],
                    "call_typed",
                  ],
                ],
              ],
              "model",
            ],
          ],
        ],
      ],
    ]);
    const out = extractTextFromClosureResponse(frame);
    expect(out.startsWith("Calling tool\n\n```tool_calls")).toBe(true);
    const jsonLine = out.split("\n")[3] ?? "";
    const parsed = JSON.parse(jsonLine) as Array<{ function: { name: string; arguments: string } }>;
    expect(parsed[0]?.function.name).toBe("edit_file");
    expect(JSON.parse(parsed[0]?.function.arguments ?? "{}")).toEqual({
      count: 3,
      replace_all: true,
      tags: ["a", 2],
      meta: { empty: null },
    });
  });
});
