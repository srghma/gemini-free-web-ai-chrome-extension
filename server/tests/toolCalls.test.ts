import { describe, expect, it } from "bun:test";
import * as fs from "node:fs";
import * as path from "node:path";
import { Except_isOk } from "../../core/types";

import { Option_isSome } from "../../core/types";
import { parseCommandsFromTurn } from "../../shared/commandParser";
import { toolCallToCommand } from "../../shared/commandParser";
import { CANONICAL_TOOL_DECLARATIONS } from "../../shared/toolCallSchemas";

import { parseToolCalls } from "../../shared/toolCalls";
import type { ExtractedTurn } from "../../shared/types";

const turn = (chatContent: string): ExtractedTurn => ({
  id: "t_proto",
  type: "ai_chat",
  status: "completed",
  chatContent,
  codeBlocks: [],
});

const parseTurnCmds = (t: ExtractedTurn) => {
  const res = parseCommandsFromTurn(t);
  expect(res.t).toBe("ok");
  return res.t === "ok" ? res.v : [];
};

describe("toolCalls protocol support (OpenAI, Anthropic, Gemini)", () => {
  it("parses OpenAI Chat Completions tool_calls JSON (both wrapped and choices-wrapped)", () => {
    const payload = JSON.stringify({
      choices: [
        {
          message: {
            role: "assistant",
            tool_calls: [
              {
                id: "call_abc",
                type: "function",
                function: { name: "bash", arguments: JSON.stringify({ command: "echo openai" }) },
              },
            ],
          },
        },
      ],
    });

    const parsed = parseToolCalls(payload);
    expect(Option_isSome(parsed.toolCalls)).toBe(true);
    if (Option_isSome(parsed.toolCalls)) {
      expect(parsed.toolCalls.v[0]?.id).toBe("call_abc");
      expect(parsed.toolCalls.v[0]?.function.name).toBe("bash");
    }

    const cmds = parseTurnCmds(turn(payload));
    expect(cmds).toHaveLength(1);
    expect(cmds[0]?.lang).toBe("bash");
    expect(cmds[0]?.code).toBe("echo openai");
  });

  it("parses OpenAI Responses API function_call inside output[]", () => {
    const payload = JSON.stringify({
      output: [
        { type: "reasoning", summary: [{ type: "summary_text", text: "thinking" }] },
        {
          type: "function_call",
          call_id: "fc_99",
          name: "python",
          arguments: JSON.stringify({ code: "print(42)" }),
        },
      ],
    });

    const cmds = parseTurnCmds(turn(payload));
    expect(cmds).toHaveLength(1);
    expect(cmds[0]?.lang).toBe("python");
    expect(cmds[0]?.code).toBe("print(42)");
  });

  it("parses Anthropic tool_use JSON blocks (single and content[] mixed with thinking/text)", () => {
    const single = JSON.stringify({
      type: "tool_use",
      id: "toolu_01",
      name: "write_file",
      input: { path: "note.txt", content: "hello anthropic" },
    });
    const cmdsSingle = parseTurnCmds(turn(single));
    expect(cmdsSingle).toHaveLength(1);
    expect(cmdsSingle[0]?.lang).toBe("write_file");
    expect(cmdsSingle[0]?.path).toBe("note.txt");
    expect(cmdsSingle[0]?.code).toBe("hello anthropic");

    const msg = JSON.stringify({
      role: "assistant",
      content: [
        { type: "thinking", thinking: "plan first" },
        { type: "text", text: "Running tool" },
        { type: "tool_use", id: "toolu_02", name: "ailib", input: { code: "print('ok')" } },
      ],
    });
    const cmdsMsg = parseTurnCmds(turn(msg));
    expect(cmdsMsg).toHaveLength(1);
    expect(cmdsMsg[0]?.lang).toBe("python");
    expect(cmdsMsg[0]?.code).toBe("print('ok')");
  });

  it("parses Anthropic XML <function_calls>/<invoke>, <antml:invoke>, bare <invoke>, and <tool_use>", () => {
    const xml = [
      "Let me check:",
      "<function_calls>",
      '  <invoke name="bash">',
      '    <parameter name="command">ls -la</parameter>',
      "  </invoke>",
      "</function_calls>",
    ].join("\n");
    const p1 = parseToolCalls(xml);
    expect(p1.content).toBe("Let me check:");
    expect(Option_isSome(p1.toolCalls)).toBe(true);
    const cmds1 = parseTurnCmds(turn(xml));
    expect(cmds1).toHaveLength(1);
    expect(cmds1[0]?.lang).toBe("bash");
    expect(cmds1[0]?.code).toBe("ls -la");

    const antml = [
      "<antml:function_calls>",
      '<antml:invoke name="write_file">',
      '<antml:parameter name="path">x.txt</antml:parameter>',
      '<antml:parameter name="content">abc</antml:parameter>',
      "</antml:invoke>",
      "</antml:function_calls>",
    ].join("\n");
    const cmds2 = parseTurnCmds(turn(antml));
    expect(cmds2).toHaveLength(1);
    expect(cmds2[0]?.lang).toBe("write_file");
    expect(cmds2[0]?.path).toBe("x.txt");
    expect(cmds2[0]?.code).toBe("abc");

    const bare = '<invoke name="cd"><parameter name="path">/tmp</parameter></invoke>';
    const cmds3 = parseTurnCmds(turn(bare));
    expect(cmds3).toHaveLength(1);
    expect(cmds3[0]?.lang).toBe("cd");
    expect(cmds3[0]?.code).toBe("/tmp");

    const toolUseXml =
      '<tool_use><name>delete_file</name><input>{"path":"old.txt"}</input></tool_use>';
    const cmds4 = parseTurnCmds(turn(toolUseXml));
    expect(cmds4).toHaveLength(1);
    expect(cmds4[0]?.lang).toBe("delete_file");
    expect(cmds4[0]?.path).toBe("old.txt");
  });

  it("parses Gemini functionCall payloads (direct and candidates[].content.parts[])", () => {
    const direct = JSON.stringify({
      functionCall: { name: "bash", args: { command: "uname -a" } },
    });
    const cmds1 = parseTurnCmds(turn(direct));
    expect(cmds1).toHaveLength(1);
    expect(cmds1[0]?.lang).toBe("bash");
    expect(cmds1[0]?.code).toBe("uname -a");

    const wrapped = JSON.stringify({
      candidates: [
        {
          content: {
            parts: [
              { text: "sure" },
              { functionCall: { name: "python", args: { code: "print(1 + 1)" } } },
            ],
          },
        },
      ],
    });
    const cmds2 = parseTurnCmds(turn(wrapped));
    expect(cmds2).toHaveLength(1);
    expect(cmds2[0]?.lang).toBe("python");
    expect(cmds2[0]?.code).toBe("print(1 + 1)");
  });

  it("maps extra agentic tools (run_shell_command, write_to_file, read_file, edit_file, list_dir, grep, glob, pwd)", () => {
    const calls = [
      { name: "run_shell_command", arguments: { command: "echo gem" } },
      { name: "write_to_file", arguments: { path: "f.txt", content: "v1" } },
      { name: "read_file", arguments: { path: "f.txt", offset: 1, limit: 5 } },
      { name: "edit_file", arguments: { path: "f.txt", old_string: "v1", new_string: "v2" } },
      { name: "list_dir", arguments: { path: "." } },
      { name: "grep", arguments: { pattern: "foo", path: "src" } },
      { name: "glob", arguments: { pattern: "*.ts" } },
      { name: "pwd", arguments: {} },
    ];
    const cmds = parseTurnCmds(turn(["```tool_calls", JSON.stringify(calls), "```"].join("\n")));
    expect(cmds).toHaveLength(8);
    expect(cmds[0]?.lang).toBe("bash");
    expect(cmds[0]?.code).toBe("echo gem");
    expect(cmds[1]?.lang).toBe("write_file");
    expect(cmds[1]?.path).toBe("f.txt");
    expect(cmds[2]?.lang).toBe("python");
    expect(cmds[2]?.code).toContain("f.txt");
    expect(cmds[3]?.lang).toBe("python");
    expect(cmds[3]?.code).toContain("old_string not found");
    expect(cmds[4]?.lang).toBe("python");
    expect(cmds[5]?.lang).toBe("python");
    expect(cmds[6]?.lang).toBe("python");
    expect(cmds[7]?.code).toBe("print(os.getcwd())");
  });

  it("google-ai-functions.json stays in sync with CANONICAL_TOOL_DECLARATIONS and every function maps cleanly", () => {
    const jsonPath = path.resolve(import.meta.dirname, "../../google-ai-functions.json");
    const raw = fs.readFileSync(jsonPath, "utf-8");
    expect(raw).toBe(`${JSON.stringify(CANONICAL_TOOL_DECLARATIONS, null, 2)}\n`);

    for (const decl of CANONICAL_TOOL_DECLARATIONS) {
      expect(decl.parameters.type).toBe("OBJECT");
      const props = Object.keys(decl.parameters.properties);
      expect(props.length).toBeGreaterThan(0);
      for (const req of decl.parameters.required ?? []) {
        expect(props).toContain(req);
      }

      const args: Record<string, unknown> = {};
      for (const req of decl.parameters.required ?? []) {
        args[req] = req === "new_string" ? "y" : "x";
      }
      const mapped = toolCallToCommand({
        id: `call_${decl.name}`,
        type: "function",
        function: { name: decl.name, arguments: JSON.stringify(args) },
      });
      expect(Except_isOk(mapped)).toBe(true);
    }
  });
});
