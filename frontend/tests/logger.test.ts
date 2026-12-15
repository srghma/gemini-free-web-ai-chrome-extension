import * as fs from "node:fs";
import * as os from "node:os";
import * as path from "node:path";
import { afterEach, describe, expect, it } from "bun:test";
import { appendWithRotation, resetLogTrackerForTests } from "../src/lib/server/logger";

describe("Log Rotation", () => {
  const tempDirs: string[] = [];

  afterEach(() => {
    resetLogTrackerForTests();
    for (const dir of tempDirs.splice(0)) {
      fs.rmSync(dir, { recursive: true, force: true });
    }
  });

  function makeTempDir(prefix: string): string {
    const dir = fs.mkdtempSync(path.join(os.tmpdir(), prefix));
    tempDirs.push(dir);
    return dir;
  }

  it("rotates backups when maxLines is reached and caps at maxBackups", () => {
    const dir = makeTempDir("gb-log-lines-");
    const file = path.join(dir, "bridge_execution.log");
    const cfg = { maxLines: 2, maxChars: 100_000, maxBackups: 2 };

    appendWithRotation(file, "line1\n", cfg);
    appendWithRotation(file, "line2\n", cfg);
    expect(fs.existsSync(`${file}.1`)).toBe(false);

    appendWithRotation(file, "line3\n", cfg);
    expect(fs.readFileSync(file, "utf-8")).toBe("line3\n");
    expect(fs.readFileSync(`${file}.1`, "utf-8")).toBe("line1\nline2\n");

    appendWithRotation(file, "line4\n", cfg);
    appendWithRotation(file, "line5\n", cfg);
    expect(fs.readFileSync(file, "utf-8")).toBe("line5\n");
    expect(fs.readFileSync(`${file}.1`, "utf-8")).toBe("line3\nline4\n");
    expect(fs.readFileSync(`${file}.2`, "utf-8")).toBe("line1\nline2\n");

    appendWithRotation(file, "line6\n", cfg);
    appendWithRotation(file, "line7\n", cfg);
    expect(fs.existsSync(`${file}.3`)).toBe(false);
    expect(fs.readFileSync(`${file}.2`, "utf-8")).toBe("line3\nline4\n");
  });

  it("initializes stats from pre-existing files across 64KB chunks and rotates on maxChars", () => {
    const dir = makeTempDir("gb-log-chars-");
    const file = path.join(dir, "bridge_websocket_raw.log");
    const big = `${"x".repeat(70_000)}\n`;
    fs.writeFileSync(file, big, "utf-8");

    const cfg = { maxLines: 1000, maxChars: 70_000, maxBackups: 1 };
    appendWithRotation(file, "fresh\n", cfg);

    expect(fs.readFileSync(file, "utf-8")).toBe("fresh\n");
    expect(fs.readFileSync(`${file}.1`, "utf-8")).toBe(big);
  });

  it("truncates active file when maxBackups <= 0", () => {
    const dir = makeTempDir("gb-log-truncate-");
    const file = path.join(dir, "bridge_execution.log");
    const cfg = { maxLines: 2, maxChars: 10_000, maxBackups: 0 };

    appendWithRotation(file, "a\n", cfg);
    appendWithRotation(file, "b\n", cfg);
    appendWithRotation(file, "c\n", cfg);

    expect(fs.readFileSync(file, "utf-8")).toBe("c\n");
    expect(fs.existsSync(`${file}.1`)).toBe(false);
  });
});
