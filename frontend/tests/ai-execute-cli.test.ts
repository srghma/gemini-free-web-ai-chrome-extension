import * as fs from "node:fs";
import * as os from "node:os";
import * as path from "node:path";
import { describe, expect, it } from "bun:test";

// Run the CLI as a real subprocess so we cover the shebang / bun-run path too.
const REPO_ROOT = path.resolve(import.meta.dirname, "../..");
const CLI = path.join(REPO_ROOT, "ai-execute");

interface RunResult {
  exitCode: number;
  stdout: string;
  stderr: string;
}

async function runCli(args: string[], stdin?: string): Promise<RunResult> {
  const proc = Bun.spawn(["bun", CLI, ...args], {
    cwd: REPO_ROOT,
    stdin: stdin !== undefined ? new TextEncoder().encode(stdin) : "ignore",
    stdout: "pipe",
    stderr: "pipe",
  });
  const [stdout, stderr] = await Promise.all([
    new Response(proc.stdout).text(),
    new Response(proc.stderr).text(),
  ]);
  const exitCode = await proc.exited;
  return { exitCode, stdout, stderr };
}

function mkTmp(prefix: string): string {
  return fs.mkdtempSync(path.join(os.tmpdir(), prefix));
}

describe("ai-execute CLI", () => {
  it("creates files from a WRITE block in a markdown file", async () => {
    const tmp = mkTmp("ai-exec-cli-write-");
    const md = path.join(tmp, "reply.md");
    fs.writeFileSync(md, ["WRITE hello.txt", "```txt", "hello world", "```"].join("\n"));

    const r = await runCli([md, "--dir", tmp, "--quiet"]);
    expect(r.exitCode).toBe(0);
    expect(fs.readFileSync(path.join(tmp, "hello.txt"), "utf-8")).toBe("hello world\n");
  });

  it("runs EXECUTE blocks and streams their output", async () => {
    const tmp = mkTmp("ai-exec-cli-exec-");
    const md = path.join(tmp, "reply.md");
    fs.writeFileSync(md, ["EXECUTE", "```bash", "echo from_cli", "```"].join("\n"));

    const r = await runCli([md, "--dir", tmp]);
    expect(r.exitCode).toBe(0);
    expect(r.stdout).toContain("from_cli");
  });

  it("handles CD before WRITE, using the new cwd", async () => {
    const tmp = mkTmp("ai-exec-cli-cd-");
    fs.mkdirSync(path.join(tmp, "sub"));
    const md = path.join(tmp, "reply.md");
    fs.writeFileSync(md, [`CD sub`, `WRITE x.txt`, "```txt", "in sub", "```"].join("\n"));

    const r = await runCli([md, "--dir", tmp, "--quiet"]);
    expect(r.exitCode).toBe(0);
    expect(fs.readFileSync(path.join(tmp, "sub", "x.txt"), "utf-8")).toBe("in sub\n");
    expect(fs.existsSync(path.join(tmp, "x.txt"))).toBe(false);
  });

  it("supports the tool_calls protocol", async () => {
    const tmp = mkTmp("ai-exec-cli-tool-");
    const md = path.join(tmp, "reply.md");
    fs.writeFileSync(
      md,
      [
        "```tool_calls",
        JSON.stringify([
          { name: "write_file", arguments: { path: "a.txt", content: "hi" } },
          { name: "bash", arguments: { command: "echo from_tool" } },
        ]),
        "```",
      ].join("\n"),
    );

    const r = await runCli([md, "--dir", tmp]);
    expect(r.exitCode).toBe(0);
    expect(fs.readFileSync(path.join(tmp, "a.txt"), "utf-8")).toBe("hi\n");
    expect(r.stdout).toContain("from_tool");
  });

  it("supports the XML-tag protocol", async () => {
    const tmp = mkTmp("ai-exec-cli-xml-");
    const md = path.join(tmp, "reply.md");
    fs.writeFileSync(
      md,
      [
        "<WRITE x.txt>",
        "```txt",
        "xml body",
        "```",
        "</WRITE>",
        "<EXECUTE>",
        "```bash",
        "echo from_xml",
        "```",
        "</EXECUTE>",
      ].join("\n"),
    );

    const r = await runCli([md, "--dir", tmp]);
    expect(r.exitCode).toBe(0);
    expect(fs.readFileSync(path.join(tmp, "x.txt"), "utf-8")).toBe("xml body\n");
    expect(r.stdout).toContain("from_xml");
  });

  it("accepts input on stdin", async () => {
    const tmp = mkTmp("ai-exec-cli-stdin-");
    const r = await runCli(
      ["--dir", tmp, "--quiet"],
      ["WRITE s.txt", "```txt", "piped", "```"].join("\n"),
    );
    expect(r.exitCode).toBe(0);
    expect(fs.readFileSync(path.join(tmp, "s.txt"), "utf-8")).toBe("piped\n");
  });

  it("--dry-run makes no changes", async () => {
    const tmp = mkTmp("ai-exec-cli-dry-");
    const md = path.join(tmp, "reply.md");
    fs.writeFileSync(md, ["WRITE nope.txt", "```txt", "x", "```"].join("\n"));

    const r = await runCli([md, "--dir", tmp, "--dry-run"]);
    expect(r.exitCode).toBe(0);
    expect(fs.existsSync(path.join(tmp, "nope.txt"))).toBe(false);
    expect(r.stdout).toContain("DRY RUN");
    expect(r.stdout).toContain("CREATE");
  });

  it("returns non-zero exit code when a command fails", async () => {
    const tmp = mkTmp("ai-exec-cli-fail-");
    const md = path.join(tmp, "reply.md");
    fs.writeFileSync(md, ["EXECUTE", "```bash", "exit 3", "```"].join("\n"));
    const r = await runCli([md, "--dir", tmp, "--quiet"]);
    expect(r.exitCode).not.toBe(0);
  });

  it("exits 0 with a warning when no commands are present", async () => {
    const tmp = mkTmp("ai-exec-cli-nop-");
    const md = path.join(tmp, "reply.md");
    fs.writeFileSync(md, "Just prose, no commands.");
    const r = await runCli([md, "--dir", tmp]);
    expect(r.exitCode).toBe(0);
    expect(r.stdout).toContain("No commands found");
  });

  it("python tool calls have ailib pre-imported", async () => {
    const tmp = mkTmp("ai-exec-cli-ailib-");
    const md = path.join(tmp, "reply.md");
    fs.writeFileSync(
      md,
      [
        "```tool_calls",
        JSON.stringify([
          { name: "python", arguments: { code: "print('ailib=' + ailib.__name__)" } },
        ]),
        "```",
      ].join("\n"),
    );
    const r = await runCli([md, "--dir", tmp]);
    expect(r.exitCode).toBe(0);
    expect(r.stdout).toContain("ailib=ailib");
  });

  it("ailib tool alias works the same way", async () => {
    const tmp = mkTmp("ai-exec-cli-ailib-alias-");
    const md = path.join(tmp, "reply.md");
    fs.writeFileSync(
      md,
      [
        "```tool_calls",
        JSON.stringify([{ name: "ailib", arguments: { code: "print('ok=' + str(bool(ailib)))" } }]),
        "```",
      ].join("\n"),
    );
    const r = await runCli([md, "--dir", tmp]);
    expect(r.exitCode).toBe(0);
    expect(r.stdout).toContain("ok=True");
  });
  it("supports fenceless XML-tag protocol", async () => {
    const tmp = mkTmp("ai-exec-cli-xml-fenceless-");
    const md = path.join(tmp, "reply.md");
    fs.writeFileSync(md, ["<WRITE x.txt>hi</WRITE>", "<EXECUTE>print(1)</EXECUTE>"].join("\n"));

    const r = await runCli([md, "--dir", tmp]);
    expect(r.exitCode).toBe(0);
    expect(fs.readFileSync(path.join(tmp, "x.txt"), "utf-8")).toBe("hi\n");
    expect(r.stdout).toContain("1");
  });

  it("auto-detects bash inside fenceless <EXECUTE>…</EXECUTE>", async () => {
    const tmp = mkTmp("ai-exec-cli-xml-bash-");
    const md = path.join(tmp, "reply.md");
    fs.writeFileSync(md, ["<EXECUTE>", "echo bash_detected_ok", "</EXECUTE>"].join("\n"));

    const r = await runCli([md, "--dir", tmp]);
    expect(r.exitCode).toBe(0);
    expect(r.stdout).toContain("bash_detected_ok");
  });
});
