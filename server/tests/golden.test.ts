import * as fs from "node:fs";
import * as path from "node:path";
import { describe, expect, it } from "bun:test";
import { summarizeTurnCommands } from "../../shared/commandParser";
import { parseMarkdownFiles } from "../../shared/mdExtractor";
import { scanResponseBlocks } from "../../shared/responseBlocks";
import type { ExtractedTurn } from "../../shared/types";

const GOLDEN_ROOT = path.resolve(import.meta.dirname, "../ai-responses-golden-files");

function simplifyResult(res: ReturnType<typeof summarizeTurnCommands>["explicitResult"]) {
  if (res.t === "ok") return { t: "ok", v: res.v };
  if (res.error.type === "empty-input") return { t: "error", error: { type: "empty-input" } };
  return {
    t: "error",
    error: {
      type: "unterminated-fence",
      fenceLang: res.error.fenceLang,
      partialCommands: res.error.partialCommands,
    },
  };
}

function parseToGolden(input: string) {
  const turn: ExtractedTurn = {
    id: "golden",
    type: "ai_chat",
    status: "completed",
    chatContent: input,
    codeBlocks: [],
  };
  const summary = summarizeTurnCommands(turn);
  const files = parseMarkdownFiles(input);
  const segments = scanResponseBlocks(input, "seg").map((seg) =>
    seg.kind === "prose"
      ? { kind: "prose", text: seg.text }
      : {
          kind: "code",
          language: seg.language,
          code: seg.code,
          closed: seg.closed,
          detectedPath: seg.detectedPath,
        },
  );
  return {
    explicit: simplifyResult(summary.explicitResult),
    manual: summary.manualCommands,
    autoExec: simplifyResult(summary.autoExecResult),
    files,
    segments,
  };
}

const goldenDirs = fs
  .readdirSync(GOLDEN_ROOT, { withFileTypes: true })
  .filter((entry) => entry.isDirectory())
  .map((entry) => entry.name)
  .sort();

describe("AI Response Golden Files", () => {
  for (const name of goldenDirs) {
    it(`matches golden file: ${name}`, () => {
      const dir = path.join(GOLDEN_ROOT, name);
      const input = fs.readFileSync(path.join(dir, "input"), "utf-8");
      const expected = JSON.parse(fs.readFileSync(path.join(dir, "expected"), "utf-8"));
      expect(parseToGolden(input)).toEqual(expected);
    });
  }
});
