import { describe, expect, it } from "bun:test";
import {
  extractCommandsFromText,
  extractCommandsFromTurn,
  getCommandParseOptions,
} from "../../shared/commandParser";

describe("Shared Command Parser", () => {
  it("parses EXECUTE with default 1h timeout and language from fence", () => {
    const cmds = extractCommandsFromText('EXECUTE\n```python\nprint("ok")\n```');
    expect(cmds).toHaveLength(1);
    expect(cmds[0]?.lang).toBe("python");
    expect(cmds[0]?.timeout).toBe("1h");
  });

  it("handles CD, WRITE, WRITE TO, DELETE, and IGNORE_PREV", () => {
    const text = [
      "CD ~/projects",
      "WRITE bad.py",
      "```python",
      "oops",
      "```",
      "IGNORE_PREV",
      "WRITE TO good.py",
      "```python",
      "print(1)",
      "```",
      "DELETE old.py",
    ].join("\n");

    const cmds = extractCommandsFromText(text);
    expect(cmds).toHaveLength(3);
    expect(cmds[0]?.lang).toBe("cd");
    expect(cmds[1]?.lang).toBe("write_file");
    expect(cmds[1]?.path).toBe("good.py");
    expect(cmds[2]?.lang).toBe("delete_file");
    expect(cmds[2]?.path).toBe("old.py");
  });

  it("ignores commands inside fenced code blocks", () => {
    expect(
      extractCommandsFromText("```md\nEXECUTE\nWRITE foo.txt\nDELETE bar.txt\n```"),
    ).toHaveLength(0);
  });

  it("pairs turn code blocks when inline EXECUTE triggers exist", () => {
    const cmds = extractCommandsFromTurn({
      id: "t1",
      type: "ai_chat",
      status: "completed",
      chatContent: "EXECUTE\nEXECUTE(timeout=5m)",
      codeBlocks: [
        { language: "bash", code: "echo hi" },
        { language: "py", code: "print(2)" },
      ],
    });
    expect(cmds).toHaveLength(2);
    expect(cmds[0]?.lang).toBe("bash");
    expect(cmds[1]?.lang).toBe("python");
    expect(cmds[1]?.timeout).toBe("5m");
  });

  it("defaults untagged EXECUTE fences to python for all providers unless disabled", () => {
    const text = 'EXECUTE\n\n```\nprint("hi")\n```';
    for (const provider of [undefined, "deepseek", "aistudio", "chatgpt"]) {
      const cmds = extractCommandsFromText(text, getCommandParseOptions(provider));
      expect(cmds).toHaveLength(1);
      expect(cmds[0]?.lang).toBe("python");
    }

    expect(extractCommandsFromText(text)).toHaveLength(1);
    expect(extractCommandsFromText(text, { allowEmptyLangExecute: false })).toHaveLength(0);

    const turn = {
      id: "t2",
      type: "ai_chat" as const,
      status: "completed" as const,
      chatContent: "EXECUTE",
      codeBlocks: [{ language: "", code: 'print("hi")' }],
    };
    expect(extractCommandsFromTurn(turn, getCommandParseOptions("aistudio"))).toHaveLength(1);
    expect(extractCommandsFromTurn(turn, { allowEmptyLangExecute: false })).toHaveLength(0);
  });
});
