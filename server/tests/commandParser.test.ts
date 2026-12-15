import { describe, expect, it } from "bun:test";
import {
  getCommandParseOptions,
  parseAutoExecCommandsFromTurn,
  parseCommands,
  parseCommandsFromTurn,
  resolveTurnManualCommands,
  summarizeTurnCommands,
  summarizeTurnCommandsFromTokens,
} from "../../shared/commandParser";
import { scanResponseTokens } from "../../shared/responseBlocks";
import {
  planTurnDispatch,
  planTurnSelectedBlocksExecution,
} from "../src/lib/server/orchestratorDispatch";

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

describe("XML-tag command protocol", () => {
  it("parses <EXECUTE>…</EXECUTE>", () => {
    const text = ["<EXECUTE>", "```python", 'print("hi")', "```", "</EXECUTE>"].join("\n");
    const cmds = parseCmds(text);
    expect(cmds).toHaveLength(1);
    expect(cmds[0]?.lang).toBe("python");
    expect(cmds[0]?.code).toContain('print("hi")');
  });

  it("parses <EXECUTE timeout=5m>", () => {
    const text = ["<EXECUTE timeout=5m>", "```bash", "echo hi", "```", "</EXECUTE>"].join("\n");
    const cmds = parseCmds(text);
    expect(cmds).toHaveLength(1);
    expect(cmds[0]?.lang).toBe("bash");
    expect(cmds[0]?.timeout).toBe("5m");
  });

  it("parses <WRITE path>…</WRITE>", () => {
    const text = ["<WRITE src/foo.ts>", "```ts", "export const x = 1", "```", "</WRITE>"].join(
      "\n",
    );
    const cmds = parseCmds(text);
    expect(cmds).toHaveLength(1);
    expect(cmds[0]?.lang).toBe("write_file");
    expect(cmds[0]?.path).toBe("src/foo.ts");
    expect(cmds[0]?.code).toContain("export const x = 1");
  });

  it("parses <DELETE> and <CD>", () => {
    const text = ["<DELETE>old.txt</DELETE>", "<CD>~/projects/thing</CD>"].join("\n");
    const cmds = parseCmds(text);
    expect(cmds).toHaveLength(2);
    expect(cmds[0]?.lang).toBe("delete_file");
    expect(cmds[0]?.path).toBe("old.txt");
    expect(cmds[1]?.lang).toBe("cd");
    expect(cmds[1]?.code).toBe("~/projects/thing");
  });

  it("parses fenceless single-line <EXECUTE>…</EXECUTE>", () => {
    const cmds = parseCmds('<EXECUTE>print("hi")</EXECUTE>');
    expect(cmds).toHaveLength(1);
    expect(cmds[0]?.lang).toBe("python");
    expect(cmds[0]?.code).toBe('print("hi")');
  });

  it("parses fenceless multi-line <EXECUTE>…</EXECUTE>", () => {
    const text = ["<EXECUTE>", "x = 1", "print(x)", "</EXECUTE>"].join("\n");
    const cmds = parseCmds(text);
    expect(cmds).toHaveLength(1);
    expect(cmds[0]?.lang).toBe("python");
    expect(cmds[0]?.code).toBe("x = 1\nprint(x)");
  });

  it("parses fenceless <WRITE foo.txt>…</WRITE>", () => {
    const cmds = parseCmds("<WRITE foo.txt>hello</WRITE>");
    expect(cmds).toHaveLength(1);
    expect(cmds[0]?.lang).toBe("write_file");
    expect(cmds[0]?.path).toBe("foo.txt");
    expect(cmds[0]?.code).toBe("hello");
  });

  it("parses mixed fenced <EXECUTE> and fenceless <WRITE> in order", () => {
    const text = [
      "<EXECUTE>",
      "```bash",
      "echo one",
      "```",
      "</EXECUTE>",
      "",
      "<WRITE out.txt>",
      "two",
      "</WRITE>",
    ].join("\n");
    const cmds = parseCmds(text);
    expect(cmds).toHaveLength(2);
    expect(cmds[0]?.lang).toBe("bash");
    expect(cmds[0]?.code).toBe("echo one");
    expect(cmds[1]?.lang).toBe("write_file");
    expect(cmds[1]?.path).toBe("out.txt");
    expect(cmds[1]?.code).toBe("two");
  });

  it("leaves XML tags inside fenced code blocks untouched", () => {
    const text = ["```md", "<EXECUTE>", "print('still text')", "</EXECUTE>", "```"].join("\n");
    const cmds = parseCmds(text);
    expect(cmds).toHaveLength(0);
  });

  it("supports <EXECUTE lang> with ``` inside or outside, preferring <EXECUTE> lang", () => {
    const bare = ["<EXECUTE python>", "echo = 1", "print(echo)", "</EXECUTE>"].join("\n");
    expect(parseCmds(bare)).toMatchObject([{ lang: "python", code: "echo = 1\nprint(echo)" }]);

    const withTimeout = ["<EXECUTE bash timeout=5m>", "python3 --version", "</EXECUTE>"].join("\n");
    expect(parseCmds(withTimeout)).toMatchObject([
      { lang: "bash", timeout: "5m", code: "python3 --version" },
    ]);

    const fenceInside = ["<EXECUTE python>", "```bash", "print(1)", "```", "</EXECUTE>"].join("\n");
    expect(parseCmds(fenceInside)).toMatchObject([{ lang: "python", code: "print(1)" }]);

    const fenceOutside = ["```bash", "<EXECUTE python>", "print(2)", "</EXECUTE>", "```"].join(
      "\n",
    );
    expect(parseCmds(fenceOutside)).toMatchObject([{ lang: "python", code: "print(2)" }]);

    const outerLangFallback = ["```bash", "<EXECUTE>", "x=1", "</EXECUTE>", "```"].join("\n");
    expect(parseCmds(outerLangFallback)).toMatchObject([{ lang: "bash", code: "x=1" }]);
  });

  it("supports <CodeBlock language=... editable>...</CodeBlock>", () => {
    const md = [
      '<CodeBlock language="python" editable>',
      "import ailib",
      "print(1)",
      "</CodeBlock>",
    ].join("\n");
    const auto = parseAutoExecCommandsFromTurn({
      id: "t_cb",
      type: "ai_chat",
      status: "completed",
      chatContent: md,
      codeBlocks: [],
    });
    expect(auto.t).toBe("ok");
    if (auto.t === "ok") {
      expect(auto.v).toMatchObject([{ lang: "python", code: "import ailib\nprint(1)" }]);
    }

    const withExecute = [
      "EXECUTE",
      '<CodeBlock language="bash" editable>',
      "echo hi",
      "</CodeBlock>",
    ].join("\n");
    expect(parseCmds(withExecute)).toMatchObject([{ lang: "bash", code: "echo hi" }]);

    const single = '<CodeBlock language="python" editable>print(2)</CodeBlock>';
    const segs = scanResponseTokens(single);
    expect(segs).toMatchObject([
      { t: "code_block", language: "python", code: "print(2)", closed: true },
    ]);

    const empty = ['<CodeBlock language="python" editable>', "</CodeBlock>"].join("\n");
    expect(scanResponseTokens(empty)).toMatchObject([
      { t: "code_block", language: "python", code: "", closed: true },
    ]);
  });

  it("auto-detects bash vs python for fenceless <EXECUTE>…</EXECUTE>", () => {
    const bashSingle = parseCmds("<EXECUTE>echo hello</EXECUTE>");
    expect(bashSingle).toHaveLength(1);
    expect(bashSingle[0]?.lang).toBe("bash");
    expect(bashSingle[0]?.code).toBe("echo hello");

    const bashMulti = parseCmds(
      ["<EXECUTE>", "cd /tmp && ls -la", "git status", "</EXECUTE>"].join("\n"),
    );
    expect(bashMulti).toHaveLength(1);
    expect(bashMulti[0]?.lang).toBe("bash");

    const pyInvocation = parseCmds("<EXECUTE>python3 -c 'print(1)'</EXECUTE>");
    expect(pyInvocation).toHaveLength(1);
    expect(pyInvocation[0]?.lang).toBe("bash");

    const shebangBash = parseCmds(
      ["<EXECUTE>", "#!/usr/bin/env bash", "x=1", "</EXECUTE>"].join("\n"),
    );
    expect(shebangBash).toHaveLength(1);
    expect(shebangBash[0]?.lang).toBe("bash");

    const shebangPy = parseCmds(
      ["<EXECUTE>", "#!/usr/bin/env python3", "x=1", "</EXECUTE>"].join("\n"),
    );
    expect(shebangPy).toHaveLength(1);
    expect(shebangPy[0]?.lang).toBe("python");

    const pyAilib = parseCmds(["<EXECUTE>", "import ailib", "print(1)", "</EXECUTE>"].join("\n"));
    expect(pyAilib).toHaveLength(1);
    expect(pyAilib[0]?.lang).toBe("python");
  });

  it("parses <escape>-wrapped XML commands (single-line, multi-line, and fenced)", () => {
    expect(parseCmds('<escape><EXECUTE python>print("hi")</EXECUTE></escape>')).toMatchObject([
      { lang: "python", code: 'print("hi")' },
    ]);

    const multiSeparate = [
      "<escape>",
      "<EXECUTE python>",
      'print("hi")',
      "</EXECUTE>",
      "</escape>",
    ].join("\n");
    expect(parseCmds(multiSeparate)).toMatchObject([{ lang: "python", code: 'print("hi")' }]);

    const multiInline = ["<escape><EXECUTE python>", 'print("hi")', "</EXECUTE></escape>"].join(
      "\n",
    );
    expect(parseCmds(multiInline)).toMatchObject([{ lang: "python", code: 'print("hi")' }]);

    const otherCmds = [
      "<escape><WRITE foo.txt>hello</WRITE></escape>",
      "<escape><DELETE>old.txt</DELETE></escape>",
      "<escape><CD>~/dir</CD></escape>",
    ].join("\n");
    expect(parseCmds(otherCmds)).toMatchObject([
      { lang: "write_file", path: "foo.txt", code: "hello" },
      { lang: "delete_file", path: "old.txt" },
      { lang: "cd", code: "~/dir" },
    ]);

    const fenced = [
      "```bash",
      '<escape><EXECUTE python>print("hi")</EXECUTE></escape>',
      "```",
    ].join("\n");
    expect(parseCmds(fenced)).toMatchObject([{ lang: "python", code: 'print("hi")' }]);

    // Inner <escape> inside payload and doc fences remain intact
    expect(
      parseCmds('<escape><EXECUTE python>print("<escape>hi</escape>")</EXECUTE></escape>'),
    ).toMatchObject([{ lang: "python", code: 'print("<escape>hi</escape>")' }]);
    expect(
      parseCmds(
        ["```md", '<escape><EXECUTE python>print("hi")</EXECUTE></escape>', "```"].join("\n"),
      ),
    ).toHaveLength(0);
  });
});

describe("tool_calls protocol (via parseCommandsFromTurn)", () => {
  const turn = (chatContent: string): Parameters<typeof parseCommandsFromTurn>[0] => ({
    id: "t_tc",
    type: "ai_chat" as const,
    status: "completed" as const,
    chatContent,
    codeBlocks: [],
  });

  it("maps a bash tool call to a bash command", () => {
    const chat = [
      "```tool_calls",
      JSON.stringify([{ name: "bash", arguments: { command: "echo hi" } }]),
      "```",
    ].join("\n");
    const cmds = parseTurnCmds(turn(chat));
    expect(cmds).toHaveLength(1);
    expect(cmds[0]?.lang).toBe("bash");
    expect(cmds[0]?.code).toBe("echo hi");
  });

  it("maps write_file/delete_file/cd tool calls", () => {
    const chat = [
      "```tool_calls",
      JSON.stringify([
        { name: "write_file", arguments: { path: "a.txt", content: "hi" } },
        { name: "delete_file", arguments: { path: "b.txt" } },
        { name: "cd", arguments: { path: "/tmp" } },
      ]),
      "```",
    ].join("\n");
    const cmds = parseTurnCmds(turn(chat));
    expect(cmds).toHaveLength(3);
    expect(cmds[0]?.lang).toBe("write_file");
    expect(cmds[0]?.path).toBe("a.txt");
    expect(cmds[1]?.lang).toBe("delete_file");
    expect(cmds[1]?.path).toBe("b.txt");
    expect(cmds[2]?.lang).toBe("cd");
    expect(cmds[2]?.code).toBe("/tmp");
  });

  it("falls back from markdown EXECUTE (markdown wins when both present)", () => {
    const chat = [
      "EXECUTE",
      "```bash",
      "echo markdown",
      "```",
      "```tool_calls",
      JSON.stringify([{ name: "bash", arguments: { command: "echo tool" } }]),
      "```",
    ].join("\n");
    const cmds = parseTurnCmds(turn(chat));
    expect(cmds.length).toBeGreaterThanOrEqual(1);
    expect(cmds[0]?.code).toBe("echo markdown");
  });
  it("maps the `ailib` tool name to python", () => {
    const chat = [
      "```tool_calls",
      JSON.stringify([{ name: "ailib", arguments: { code: "print(1)" } }]),
      "```",
    ].join("\n");
    const cmds = parseTurnCmds(turn(chat));
    expect(cmds).toHaveLength(1);
    expect(cmds[0]?.lang).toBe("python");
    expect(cmds[0]?.code).toBe("print(1)");
  });

  it("resolveTurnManualCommands exposes standalone scripts when no EXECUTE is present", () => {
    const chat = [
      "Try running these:",
      "```bash",
      "echo one",
      "```",
      "```python",
      "print(2)",
      "```",
    ].join("\n");
    const cmds = resolveTurnManualCommands(turn(chat));
    expect(cmds).toHaveLength(2);
    expect(cmds[0]).toMatchObject({ lang: "bash", code: "echo one" });
    expect(cmds[1]).toMatchObject({ lang: "python", code: "print(2)" });
  });

  it("parseAutoExecCommandsFromTurn auto-runs only when a single python script imports/uses ailib", () => {
    const singleAilib = turn(["```python", "import ailib", "print(1)", "```"].join("\n"));
    const resOk = parseAutoExecCommandsFromTurn(singleAilib);
    expect(resOk.t).toBe("ok");
    if (resOk.t === "ok") {
      expect(resOk.v).toHaveLength(1);
      expect(resOk.v[0]?.lang).toBe("python");
    }

    const singleNoAilib = turn(["```python", "print(1)", "```"].join("\n"));
    const resNoAilib = parseAutoExecCommandsFromTurn(singleNoAilib);
    expect(resNoAilib.t === "ok" ? resNoAilib.v : []).toEqual([]);

    const singleBash = turn(["```bash", "echo ailib", "```"].join("\n"));
    const resBash = parseAutoExecCommandsFromTurn(singleBash);
    expect(resBash.t === "ok" ? resBash.v : []).toEqual([]);

    const twoScripts = turn(
      ["```python", "import ailib", "```", "```python", "import ailib", "```"].join("\n"),
    );
    const resTwo = parseAutoExecCommandsFromTurn(twoScripts);
    expect(resTwo.t === "ok" ? resTwo.v : []).toEqual([]);

    const mixedScripts = turn(
      ["```python", "import ailib", "```", "```bash", "ls", "```"].join("\n"),
    );
    const resMixed = parseAutoExecCommandsFromTurn(mixedScripts);
    expect(resMixed.t === "ok" ? resMixed.v : []).toEqual([]);

    const untagged = turn(["```", "import ailib", "```"].join("\n"));
    const resUntagged = parseAutoExecCommandsFromTurn(untagged);
    expect(resUntagged.t === "ok" ? resUntagged.v : []).toEqual([]);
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

  it("summarizeTurnCommandsFromTokens computes manual, scripts, and autoExec in a single token pass", () => {
    const md = [
      "```json",
      '{"note": "not a tool call"}',
      "```",
      "```py",
      "import ailib",
      "ailib.log_ok('done')",
      "```",
    ].join("\n");
    const t = turn(md);
    const summary = summarizeTurnCommandsFromTokens(t, scanResponseTokens(md));
    expect(summary.scriptBlocks).toHaveLength(1);
    expect(summary.manualCommands).toHaveLength(1);
    expect(summary.autoExecResult.t).toBe("ok");
    if (summary.autoExecResult.t === "ok") {
      expect(summary.autoExecResult.v).toHaveLength(1);
      expect(summary.autoExecResult.v[0]?.lang).toBe("python");
    }
  });

  it("resolveTurnManualCommands keeps explicit EXECUTE priority while scriptBlocks exposes all scripts", () => {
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
  });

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
