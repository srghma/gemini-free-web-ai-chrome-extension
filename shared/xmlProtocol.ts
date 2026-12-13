import { assertNever } from "../core/asserts";
import { scanResponseTokens } from "./responseBlocks";

/**
 * Compatibility adapter translating XML-tag protocol commands into markdown
 * using the canonical single-pass `scanResponseTokens` scanner.
 */
export function xmlToMarkdown(text: string): string {
  const out: string[] = [];
  for (const tok of scanResponseTokens(text)) {
    switch (tok.t) {
      case "prose_line":
        out.push(tok.text);
        break;
      case "directive": {
        const d = tok.directive;
        switch (d.t) {
          case "cd":
            out.push(`CD ${d.path}`);
            break;
          case "delete":
            out.push(`DELETE ${d.path}`);
            break;
          case "write":
            out.push(`WRITE ${d.path}`);
            break;
          case "execute":
            out.push(d.timeout === "1h" ? "EXECUTE" : `EXECUTE(timeout=${d.timeout})`);
            break;
          case "ignore_prev":
            out.push("IGNORE_PREV");
            break;
          default:
            assertNever(d);
        }
        break;
      }
      case "code_block":
        out.push(tok.raw);
        break;
      case "xml_command":
        out.push(
          tok.kind === "execute"
            ? tok.timeout === "1h"
              ? "EXECUTE"
              : `EXECUTE(timeout=${tok.timeout})`
            : `WRITE ${tok.path}`,
        );
        out.push(`\`\`\`${tok.language}`);
        out.push(tok.code);
        out.push("```");
        break;
      default:
        assertNever(tok);
    }
  }
  return out.join("\n");
}
