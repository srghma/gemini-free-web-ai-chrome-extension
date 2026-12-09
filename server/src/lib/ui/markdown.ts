import {
  extractPathFromLines,
  matchFileBanner,
  matchWriteDirective,
} from "../../../../shared/mdExtractor";

export type MessageSegment =
  | { kind: "prose"; id: string; text: string }
  | {
      kind: "code";
      id: string;
      language: string;
      code: string;
      detectedPath: string | null;
    };

function detectCommentPath(code: string): string | null {
  const firstLine = code.replace(/\r\n/g, "\n").split("\n")[0]?.trim() ?? "";
  if (!firstLine) return null;
  const banner = matchFileBanner(firstLine);
  if (banner) return banner;
  const writeDir = matchWriteDirective(firstLine);
  if (writeDir) return writeDir;
  const m = firstLine.match(/^(?:\/\/|#|--|;|%)\s*(?:file:\s*)?([^\s]+)\s*$/i);
  if (m?.[1] && /[./]/.test(m[1]) && !/^https?:\/\//i.test(m[1])) {
    return m[1].trim();
  }
  return null;
}

export function splitMarkdownSegments(rawText: string, turnId: string): MessageSegment[] {
  if (!rawText) return [];
  const lines = rawText.replace(/\r\n/g, "\n").split("\n");
  const segments: MessageSegment[] = [];

  let proseLines: string[] = [];
  let codeLines: string[] = [];
  let fenceLang = "";
  let inFence = false;
  let segIdx = 0;

  const flushProse = () => {
    const text = proseLines.join("\n").trim();
    if (text) {
      segments.push({ kind: "prose", id: `${turnId}_p_${segIdx++}`, text });
    }
  };

  for (const line of lines) {
    const trimmed = line.trim();
    if (inFence) {
      if (/^```\s*$/.test(trimmed)) {
        const code = codeLines.join("\n");
        const detectedPath = extractPathFromLines(proseLines) ?? detectCommentPath(code);
        flushProse();
        segments.push({
          kind: "code",
          id: `${turnId}_c_${segIdx++}`,
          language: fenceLang || "text",
          code,
          detectedPath,
        });
        proseLines = [];
        codeLines = [];
        fenceLang = "";
        inFence = false;
      } else {
        codeLines.push(line);
      }
      continue;
    }

    if (trimmed.startsWith("```")) {
      inFence = true;
      fenceLang = trimmed.slice(3).trim().toLowerCase();
      codeLines = [];
      continue;
    }

    proseLines.push(line);
  }

  if (inFence) {
    const code = codeLines.join("\n");
    const detectedPath = extractPathFromLines(proseLines) ?? detectCommentPath(code);
    flushProse();
    segments.push({
      kind: "code",
      id: `${turnId}_c_${segIdx++}`,
      language: fenceLang || "text",
      code,
      detectedPath,
    });
  } else {
    flushProse();
  }

  return segments;
}
