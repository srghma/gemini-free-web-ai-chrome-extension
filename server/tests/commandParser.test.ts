import { describe, expect, it } from "bun:test";
import {
  getCommandParseOptions,
  parseCommands,
  parseCommandsFromTurn,
} from "../../shared/commandParser";

function parseCmds(text: string, opts?: Parameters<typeof parseCommands>[1]) {
  const res = parseCommands(text, opts);
  if (res.t === "ok") return res.v;
  return res.error.type === "unterminated-fence" ? res.error.partialCommands : [];
}

function parseTurnCmds(
  turn: Parameters<typeof parseCommandsFromTurn>[0],
  opts?: Parameters<typeof parseCommandsFromTurn>[1],
) {
  const res = parseCommandsFromTurn(turn, opts);
  if (res.t === "ok") return res.v;
  return res.error.type === "unterminated-fence" ? res.error.partialCommands : [];
}

describe("Shared Command Parser", () => {
  it("parses EXECUTE with default 1h timeout and language from fence", () => {
    const cmds = parseCmds('EXECUTE\n```python\nprint("ok")\n```');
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

    const cmds = parseCmds(text);
    expect(cmds).toHaveLength(3);
    expect(cmds[0]?.lang).toBe("cd");
    expect(cmds[1]?.lang).toBe("write_file");
    expect(cmds[1]?.path).toBe("good.py");
    expect(cmds[2]?.lang).toBe("delete_file");
    expect(cmds[2]?.path).toBe("old.py");
  });

  it("ignores commands inside fenced code blocks", () => {
    expect(parseCmds("```md\nEXECUTE\nWRITE foo.txt\nDELETE bar.txt\n```")).toHaveLength(0);
  });

  it("pairs turn code blocks when inline EXECUTE triggers exist", () => {
    const cmds = parseTurnCmds({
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

  it("does not pair a prose mention of EXECUTE with a code block (backlog #4)", () => {
    const cmds = parseTurnCmds({
      id: "t_prose",
      type: "ai_chat",
      status: "completed",
      chatContent: "I will EXECUTE that for you when ready.",
      codeBlocks: [{ language: "python", code: "danger()" }],
    });
    expect(cmds).toHaveLength(0);
  });

  it("does not zip-pair when bare EXECUTE count mismatches code blocks (backlog #4)", () => {
    const cmds = parseTurnCmds({
      id: "t_mismatch",
      type: "ai_chat",
      status: "completed",
      chatContent: "EXECUTE\nEXECUTE",
      codeBlocks: [{ language: "python", code: "danger()" }],
    });
    // Falls back to synthesized path: the fence binds to the second EXECUTE
    // only; must not run the block twice.
    expect(cmds).toHaveLength(1);
  });

  it("defaults untagged EXECUTE fences to python for all providers unless disabled", () => {
    const text = 'EXECUTE\n\n```\nprint("hi")\n```';
    for (const provider of [undefined, "deepseek", "aistudio", "chatgpt"]) {
      const cmds = parseCmds(text, getCommandParseOptions(provider));
      expect(cmds).toHaveLength(1);
      expect(cmds[0]?.lang).toBe("python");
    }

    expect(parseCmds(text)).toHaveLength(1);
    expect(parseCmds(text, { allowEmptyLangExecute: false })).toHaveLength(0);

    const turn = {
      id: "t2",
      type: "ai_chat" as const,
      status: "completed" as const,
      chatContent: "EXECUTE",
      codeBlocks: [{ language: "", code: 'print("hi")' }],
    };
    expect(parseTurnCmds(turn, getCommandParseOptions("aistudio"))).toHaveLength(1);
    expect(parseTurnCmds(turn, { allowEmptyLangExecute: false })).toHaveLength(0);
  });

  it("parseCommands returns typed errors for empty input / unterminated fence", () => {
    expect(parseCommands("")).toEqual({ t: "error", error: { type: "empty-input" } });
    expect(parseCommands("   ")).toEqual({ t: "error", error: { type: "empty-input" } });

    const unterminated = parseCommands("EXECUTE\n```python\nprint(1)");
    expect(unterminated.t).toBe("error");
    if (unterminated.t === "error") {
      expect(unterminated.error.type).toBe("unterminated-fence");
    }

    const ok = parseCommands('EXECUTE\n```python\nprint("ok")\n```');
    expect(ok.t).toBe("ok");
    if (ok.t === "ok") {
      expect(ok.v).toHaveLength(1);
      expect(ok.v[0]?.lang).toBe("python");
    }
  });

  it("parseCommandsFromTurn returns typed errors and valid commands", () => {
    const turn = {
      id: "t3",
      type: "ai_chat" as const,
      status: "completed" as const,
      chatContent: "EXECUTE",
      codeBlocks: [{ language: "python", code: 'print("hi")' }],
    };
    const r = parseCommandsFromTurn(turn);
    expect(r.t).toBe("ok");
    if (r.t === "ok") expect(r.v).toHaveLength(1);
  });
});
