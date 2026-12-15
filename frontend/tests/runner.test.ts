import { describe, expect, it } from "bun:test";
import { DEFAULT_TIMEOUT_MS, executeTask, parseTimeoutMs } from "../src/lib/server/runner";

describe("Subprocess Runner", () => {
  it("defaults global timeout to 1h (3600s)", () => {
    expect(DEFAULT_TIMEOUT_MS).toBe(3600_000);
    expect(parseTimeoutMs(undefined)).toBe(3600_000);
    expect(parseTimeoutMs("2m")).toBe(120_000);
  });

  it("executes python with ailib pre-imported and captures Report stdout", async () => {
    const res = await executeTask(
      "python",
      'r = ailib.Report()\nwith r.step("check") as s:\n    s.add("ok_ailib")\nr.finish(clipboard=False)',
      10_000,
    );
    expect(res.exitCode).toBe(0);
    expect(res.output).toContain("=== check ===");
    expect(res.output).toContain("ok_ailib");
  });

  it("executes bash, node, and bun", async () => {
    const rBash = await executeTask("bash", "echo bash_ok", 5000);
    expect(rBash.exitCode).toBe(0);
    expect(rBash.output).toContain("bash_ok");

    const rNode = await executeTask("node", 'console.log("node_ok", 2 + 3)', 5000);
    expect(rNode.exitCode).toBe(0);
    expect(rNode.output).toContain("node_ok 5");

    const rBun = await executeTask("bun", 'console.log("bun_ok")', 5000);
    expect(rBun.exitCode).toBe(0);
    expect(rBun.output).toContain("bun_ok");
  });

  it("kills timed-out subprocesses cleanly", async () => {
    const res = await executeTask("bash", "sleep 2; echo late", 250);
    expect(res.timedOut).toBe(true);
    expect(res.exitCode).toBe(124);
  });
});
