import * as fs from "node:fs";
import * as os from "node:os";
import * as path from "node:path";
import { describe, expect, it } from "bun:test";
import {
  applyWriteFiles,
  executeCd,
  executeDeleteFile,
  executeWriteFile,
  listDirectories,
  planWriteFiles,
} from "../src/lib/server/fsOps";
import { getOrCreateTab } from "../src/lib/server/state";

describe("Server Filesystem Ops", () => {
  it("creates, detects unchanged, updates, and deletes files", () => {
    const tmp = fs.mkdtempSync(path.join(os.tmpdir(), "gb-fs-"));
    const session = getOrCreateTab("tab_fs");
    expect(executeCd(session, tmp).exitCode).toBe(0);

    const r1 = executeWriteFile(session, "nested/a.py", "print(1)   \n\n");
    expect(r1.exitCode).toBe(0);
    expect(r1.output).toStartWith("CREATE:");
    expect(fs.readFileSync(path.join(tmp, "nested/a.py"), "utf-8")).toBe("print(1)\n");

    const r2 = executeWriteFile(session, "nested/a.py", "print(1)");
    expect(r2.output).toStartWith("UNCHANGED:");

    const r3 = executeWriteFile(session, "nested/a.py", "print(2)");
    expect(r3.output).toStartWith("UPDATE:");

    const rDel = executeDeleteFile(session, "nested/a.py");
    expect(rDel.output).toStartWith("DELETED:");
    expect(fs.existsSync(path.join(tmp, "nested/a.py"))).toBe(false);
  });

  it("plans and applies batch writes and lists directories for autocomplete", () => {
    const tmp = fs.mkdtempSync(path.join(os.tmpdir(), "gb-plan-"));
    fs.mkdirSync(path.join(tmp, "alpha"));
    fs.mkdirSync(path.join(tmp, "alpine"));
    fs.mkdirSync(path.join(tmp, "beta"));

    const session = getOrCreateTab("tab_plan");
    session.cwd = tmp;

    expect(listDirectories(session, "al")).toEqual(["alpha/", "alpine/"]);

    const plan = planWriteFiles(session, [{ relativePath: "sub/x.txt", content: "hi" }]);
    expect(plan[0]?.action).toBe("CREATE");

    const applied = applyWriteFiles(session, [{ relativePath: "sub/x.txt", content: "hi" }]);
    expect(applied[0]?.ok).toBe(true);
    expect(fs.readFileSync(path.join(tmp, "sub/x.txt"), "utf-8")).toBe("hi\n");
  });
});
