import { describe, expect, it } from "bun:test";
import {
  extractPathFromLines,
  isLooksLikePath,
  matchFileBanner,
  matchHeadingPath,
  matchListOrLabelPath,
  matchWriteDirective,
  parseMarkdownFiles,
} from "../../shared/mdExtractor";

describe("Shared Markdown File Extractor", () => {
  it("detects FILE banners and WRITE directives", () => {
    expect(matchFileBanner("==== FILE: src/server.py ====")).toBe("src/server.py");
    expect(matchWriteDirective("WRITE ./src/foo.ts")).toBe("./src/foo.ts");
    expect(matchWriteDirective("WRITE TO src/bar.py")).toBe("src/bar.py");
  });

  it("detects markdown headings and list/label paths", () => {
    expect(matchHeadingPath("### `extension/src/content.ts`")).toBe("extension/src/content.ts");
    expect(matchHeadingPath("### 1. src/app.py")).toBe("src/app.py");
    expect(matchListOrLabelPath("1. **`src/index.ts`**:")).toBe("src/index.ts");
    expect(matchListOrLabelPath("File: ./config.json")).toBe("./config.json");
    expect(matchListOrLabelPath("- `tests/test_exec.py`")).toBe("tests/test_exec.py");
  });

  it("picks the latest path in preceding lines and parses full markdown blocks", () => {
    const lines = [
      "First update this file:",
      "### `src/old.py`",
      "Actually write to:",
      "File: server/src/cli.ts:",
    ];
    expect(extractPathFromLines(lines)).toBe("server/src/cli.ts");
    expect(isLooksLikePath("https://example.com/a.js")).toBe(false);
    expect(isLooksLikePath("justwords")).toBe(false);

    const md = [
      "### `src/a.py`",
      "```python",
      "print(1)",
      "```",
      "WRITE src/b.ts",
      "```ts",
      "export const x = 1;",
      "```",
    ].join("\n");
    const blocks = parseMarkdownFiles(md);
    expect(blocks).toHaveLength(2);
    expect(blocks[0]?.relativePath).toBe("src/a.py");
    expect(blocks[1]?.relativePath).toBe("src/b.ts");
  });
});
