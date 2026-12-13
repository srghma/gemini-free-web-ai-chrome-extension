/**
 * Translate the XML-tag command protocol into the equivalent markdown
 * protocol so the existing parser handles both forms:
 *
 *   <EXECUTE>…</EXECUTE>            →  EXECUTE
 *   <EXECUTE timeout=5m>…</EXECUTE> →  EXECUTE(timeout=5m)
 *   <WRITE path>…</WRITE>           →  WRITE path
 *   <DELETE>path</DELETE>           →  DELETE path
 *   <CD>path</CD>                   →  CD path
 *
 * Both fenced and fenceless payloads (including single-line tags) are supported;
 * outer fenced code blocks are left untouched so a model can safely *display*
 * the protocol as an example.
 */
type XmlBlockState = {
  tag: "EXECUTE" | "WRITE";
  lang: "python" | "text";
  body: string[];
  inBodyFence: boolean;
  useStandaloneClose: boolean;
};

const XML_EXEC_SINGLE_RE =
  /^[ \t]*<EXECUTE(?:\s+timeout=["']?([^"'\s>]+)["']?)?\s*>(.*)<\/EXECUTE\s*>[ \t]*$/i;
const XML_WRITE_SINGLE_RE = /^[ \t]*<WRITE\s+([^\s>]+?)\s*>(.*)<\/WRITE\s*>[ \t]*$/i;
const XML_EXEC_OPEN_RE = /^[ \t]*<EXECUTE(?:\s+timeout=["']?([^"'\s>]+)["']?)?\s*>[ \t]*$/i;
const XML_WRITE_OPEN_RE = /^[ \t]*<WRITE\s+([^\s>]+?)\s*>[ \t]*$/i;
const XML_DELETE_RE = /^[ \t]*<DELETE>([^<]+?)<\/DELETE>[ \t]*$/i;
const XML_CD_RE = /^[ \t]*<CD>([^<]+?)<\/CD>[ \t]*$/i;

function hasStandaloneClose(lines: string[], fromIdx: number, tag: "EXECUTE" | "WRITE"): boolean {
  const closeRe = new RegExp(`^[ \\t]*<\\/${tag}\\s*>[ \\t]*$`, "i");
  let fence = false;
  for (const l of lines.slice(fromIdx)) {
    if (/^\s*```/.test(l)) {
      fence = !fence;
      continue;
    }
    if (fence) continue;
    if (closeRe.test(l)) return true;
    if (XML_EXEC_OPEN_RE.test(l) || XML_WRITE_OPEN_RE.test(l)) return false;
  }
  return false;
}

function flushXmlBody(pending: XmlBlockState, outputLines: string[]): void {
  const firstNonEmpty = pending.body.find((l) => l.trim().length > 0);
  if (firstNonEmpty !== undefined && /^\s*```/.test(firstNonEmpty)) {
    for (const b of pending.body) outputLines.push(b);
  } else {
    outputLines.push(`\`\`\`${pending.lang}`);
    for (const b of pending.body) outputLines.push(b);
    outputLines.push("```");
  }
}

export function xmlToMarkdown(text: string): string {
  const inputLines = text.replace(/\r\n/g, "\n").split("\n");
  const outputLines: string[] = [];
  let inFence = false;
  let pending: XmlBlockState | null = null;

  for (let i = 0; i < inputLines.length; i++) {
    const line = inputLines[i] ?? "";

    if (pending) {
      if (/^\s*```/.test(line)) {
        pending.inBodyFence = !pending.inBodyFence;
        pending.body.push(line);
        continue;
      }
      if (!pending.inBodyFence) {
        if (pending.useStandaloneClose) {
          const closeRe = new RegExp(`^[ \\t]*<\\/${pending.tag}\\s*>[ \\t]*$`, "i");
          if (closeRe.test(line)) {
            flushXmlBody(pending, outputLines);
            pending = null;
            continue;
          }
        } else {
          const inlineCloseRe = new RegExp(`^(.*?)<\\/${pending.tag}\\s*>`, "i");
          const mClose = line.match(inlineCloseRe);
          if (mClose) {
            const lead = mClose[1] ?? "";
            if (lead.length > 0) pending.body.push(lead);
            flushXmlBody(pending, outputLines);
            pending = null;
            continue;
          }
        }
      }
      pending.body.push(line);
      continue;
    }

    if (/^\s*```/.test(line)) {
      inFence = !inFence;
      outputLines.push(line);
      continue;
    }
    if (inFence) {
      outputLines.push(line);
      continue;
    }

    const mExecSingle = line.match(XML_EXEC_SINGLE_RE);
    if (mExecSingle) {
      const timeout = mExecSingle[1];
      const body = mExecSingle[2] ?? "";
      outputLines.push(timeout ? `EXECUTE(timeout=${timeout})` : "EXECUTE");
      outputLines.push("```python");
      outputLines.push(body);
      outputLines.push("```");
      continue;
    }

    const mWriteSingle = line.match(XML_WRITE_SINGLE_RE);
    if (mWriteSingle?.[1]) {
      const writePath = mWriteSingle[1];
      const body = mWriteSingle[2] ?? "";
      outputLines.push(`WRITE ${writePath}`);
      outputLines.push("```text");
      outputLines.push(body);
      outputLines.push("```");
      continue;
    }

    const mExecOpen = line.match(XML_EXEC_OPEN_RE);
    if (mExecOpen) {
      const timeout = mExecOpen[1];
      outputLines.push(timeout ? `EXECUTE(timeout=${timeout})` : "EXECUTE");
      pending = {
        tag: "EXECUTE",
        lang: "python",
        body: [],
        inBodyFence: false,
        useStandaloneClose: hasStandaloneClose(inputLines, i + 1, "EXECUTE"),
      };
      continue;
    }

    const mWriteOpen = line.match(XML_WRITE_OPEN_RE);
    if (mWriteOpen?.[1]) {
      outputLines.push(`WRITE ${mWriteOpen[1]}`);
      pending = {
        tag: "WRITE",
        lang: "text",
        body: [],
        inBodyFence: false,
        useStandaloneClose: hasStandaloneClose(inputLines, i + 1, "WRITE"),
      };
      continue;
    }

    let transformed = line;
    transformed = transformed.replace(XML_DELETE_RE, (_m, p: string) => `DELETE ${p.trim()}`);
    transformed = transformed.replace(XML_CD_RE, (_m, p: string) => `CD ${p.trim()}`);
    outputLines.push(transformed);
  }

  if (pending) {
    for (const b of pending.body) outputLines.push(b);
  }

  return outputLines.join("\n");
}
