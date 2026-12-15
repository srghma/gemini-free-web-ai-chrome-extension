import { describe, expect, it } from "bun:test";
import {
  getCommandParseOptions,
  hasExecutableCommands,
  parseCommands,
  parseCommandsFromTurn,
  summarizeTurnCommands,
  summarizeTurnCommandsFromTokens,
} from "../../shared/commandParser";
import { scanResponseTokens } from "../../shared/responseBlocks";
import {
  planTurnDispatch,
  planTurnSelectedBlocksExecution,
} from "../src/lib/server/orchestratorDispatch";

function parseTurnCmds(
  turn: Parameters<typeof parseCommandsFromTurn>[0],
  opts?: Parameters<typeof parseCommandsFromTurn>[1],
) {
  const res = parseCommandsFromTurn(turn, opts);
  if (res.t === "ok") return res.v;
  return res.error.type === "unterminated-fence" ? res.error.partialCommands : [];
}

const turn = (chatContent: string): Parameters<typeof parseCommandsFromTurn>[0] => ({
  id: "t_tc",
  type: "ai_chat" as const,
  status: "completed" as const,
  chatContent,
  codeBlocks: [],
});

describe("Shared Command Parser (Turn codeBlocks & Options)", () => {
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
    expect(cmds).toHaveLength(1);
  });

  it("defaults untagged EXECUTE fences to python for all providers unless disabled", () => {
    const text = 'EXECUTE\n\n```\nprint("hi")\n```';
    for (const provider of [undefined, "deepseek", "aistudio", "chatgpt"]) {
      const res = parseCommands(text, getCommandParseOptions(provider));
      expect(res.t === "ok" ? res.v : []).toHaveLength(1);
    }

    const disabled = parseCommands(text, { allowEmptyLangExecute: false });
    expect(disabled.t === "ok" ? disabled.v : []).toHaveLength(0);

    const cbTurn = {
      id: "t2",
      type: "ai_chat" as const,
      status: "completed" as const,
      chatContent: "EXECUTE",
      codeBlocks: [{ language: "", code: 'print("hi")' }],
    };
    expect(parseTurnCmds(cbTurn, getCommandParseOptions("aistudio"))).toHaveLength(1);
    expect(parseTurnCmds(cbTurn, { allowEmptyLangExecute: false })).toHaveLength(0);
  });

  it("parseCommands returns typed errors and hasExecutableCommands reflects partial/valid commands", () => {
    expect(parseCommands("")).toEqual({ t: "error", error: { type: "empty-input" } });
    expect(parseCommands("   ")).toEqual({ t: "error", error: { type: "empty-input" } });
    const unterminated = parseCommands("EXECUTE\n```python\nprint(1)");
    expect(unterminated.t).toBe("error");
    if (unterminated.t === "error") {
      expect(unterminated.error.type).toBe("unterminated-fence");
    }
    expect(hasExecutableCommands('EXECUTE\n```python\nprint("ok")\n```')).toBe(true);
    expect(hasExecutableCommands("Just prose")).toBe(false);
  });

  it("summarizeTurnCommands exposes all scriptBlocks even when explicit EXECUTE takes priority", () => {
    const md = [
      "EXECUTE",
      "```bash",
      "echo explicit",
      "```",
      "Optional second script:",
      "```bash",
      "echo optional",
      "```",
    ].join("\n");
    const summary = summarizeTurnCommands(turn(md));
    expect(summary.scriptBlocks).toHaveLength(2);
    expect(summary.manualCommands).toHaveLength(1);
    expect(summary.manualCommands[0]?.code).toBe("echo explicit");

    const singleAilib = ['```json', '{"note": "not a tool call"}', '```', '```py', "import ailib", "ailib.log_ok('done')", '```'].join("\n");
    const tokSummary = summarizeTurnCommandsFromTokens(turn(singleAilib), scanResponseTokens(singleAilib));
    expect(tokSummary.scriptBlocks).toHaveLength(1);
    expect(tokSummary.autoExecResult.t).toBe("ok");
  });
});

describe("Orchestrator Dispatch Planning", () => {
  it("planTurnDispatch auto-enqueues single python+ailib turn and stops on bash or multi-script turns", () => {
    const baseSession = {
      isPrinting: false,
      pendingVariantChoice: null,
      handledTurnIds: new Set<string>(),
      provider: "aistudio",
      autoExecute: true,
    };

    const autoPlan = planTurnDispatch({
      ...baseSession,
      turns: [turn(["```python", "import ailib", "print(1)", "```"].join("\n"))],
    });
    expect(autoPlan.t).toBe("some");
    if (autoPlan.t === "some") expect(autoPlan.v.t).toBe("enqueue");

    const bashPlan = planTurnDispatch({
      ...baseSession,
      turns: [turn(["```bash", "echo ailib", "```"].join("\n"))],
    });
    expect(bashPlan.t).toBe("some");
    if (bashPlan.t === "some") expect(bashPlan.v.t).toBe("mark_handled");

    const multiPlan = planTurnDispatch({
      ...baseSession,
      turns: [
        turn(["```python", "import ailib", "```", "```python", "import ailib", "```"].join("\n")),
      ],
    });
    expect(multiPlan.t).toBe("some");
    if (multiPlan.t === "some") expect(multiPlan.v.t).toBe("mark_handled");
  });

  it("planTurnSelectedBlocksExecution extracts commands for checked script blocks", () => {
    const plan = planTurnSelectedBlocksExecution([
      { blockId: "b1", lang: "bash", code: "echo selected" },
    ]);
    expect(plan.t).toBe("ok");
    if (plan.t === "ok") {
      expect(plan.v.blockId).toBe("b1");
      expect(plan.v.commands).toMatchObject([{ lang: "bash", code: "echo selected" }]);
    }
  });

  it("planTurnSelectedBlocksExecution handles multi-block selection, malformed tool_calls, and empty input", () => {
    const multi = planTurnSelectedBlocksExecution([
      { blockId: "b1", lang: "bash", code: "echo 1" },
      {
        blockId: "b2",
        lang: "tool_calls",
        code: '[{"name":"bash","arguments":{"command":"echo 2"}',
      },
    ]);
    expect(multi.t).toBe("ok");
    if (multi.t === "ok") {
      expect(multi.v.blockId).toBeUndefined();
      expect(multi.v.commands).toMatchObject([
        { lang: "bash", code: "echo 1" },
        { lang: "bash", code: "echo 2" },
      ]);
    }

    const empty = planTurnSelectedBlocksExecution([
      { blockId: "b3", lang: "markdown", code: "# hi" },
    ]);
    expect(empty.t).toBe("error");
  });
});
