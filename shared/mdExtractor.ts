export interface FileBlock {
  index: number;
  relativePath: string;
  content: string;
  language: string;
}

export type FileAction = "CREATE" | "UPDATE" | "UNCHANGED";

export interface PlannedFile {
  block: FileBlock;
  fullPath: string;
  normalizedNewContent: string;
  action: FileAction;
  sizeBytes: number;
  existingContent?: string;
}

export function cleanToken(raw: string): string {
  return raw.replace(/^[\s`*:#]+/, "").replace(/[\s`*:#]+$/, "");
}

export function isLooksLikePath(candidate: string): boolean {
  if (!candidate || /\s/.test(candidate)) return false;
  if (candidate === "." || candidate === "..") return false;
  if (!/[./]/.test(candidate)) return false;
  if (/^https?:\/\//i.test(candidate)) return false;
  return /[a-zA-Z0-9_\-\[\]]+$/.test(candidate);
}

export function matchFileBanner(line: string): string | null {
  const match = line.match(/^={3,}\s*FILE:\s*([^\s=]+)/);
  return match?.[1] ? match[1].trim() : null;
}

export function matchWriteDirective(line: string): string | null {
  const writeTo = line.match(/^WRITE(?:\s+TO)?\s+['"]?([^\s'"`]+)['"]?\s*$/i);
  if (!writeTo?.[1]) return null;
  const candidate = writeTo[1].trim();
  return isLooksLikePath(candidate) || candidate.includes("/") || candidate.includes(".")
    ? candidate
    : null;
}

export function matchHeadingPath(line: string): string | null {
  if (!/^#{1,6}\s+/.test(line)) return null;

  const backticked = line.match(/`([^`]+)`/);
  if (backticked?.[1]) {
    const candidate = backticked[1].trim();
    if (isLooksLikePath(candidate)) return candidate;
  }

  const stripped = line.replace(/^#{1,6}\s+(?:\d+[.)]\s*)?/, "").trim();
  const firstToken = cleanToken(stripped.split(/\s+/)[0] ?? "");
  return isLooksLikePath(firstToken) ? firstToken : null;
}

export function matchListOrLabelPath(line: string): string | null {
  let s = line.trim();
  s = s.replace(/^(?:[-*+]|\d+[.)])\s+/, "").trim();
  s = s.replace(/^file:\s*/i, "").trim();
  s = s.replace(/:+$/, "").trim();
  s = s.replace(/^\*\*(.+)\*\*$/, "$1").trim();
  s = s.replace(/:+$/, "").trim();
  s = s.replace(/^`([^`]+)`$/, "$1").trim();

  return isLooksLikePath(s) ? s : null;
}

export function extractPathFromLines(lines: string[]): string | null {
  let detected: string | null = null;

  for (const rawLine of lines) {
    const trimmed = rawLine.trim();
    if (!trimmed) continue;

    const banner = matchFileBanner(trimmed);
    if (banner) {
      detected = banner;
      continue;
    }

    const writeDir = matchWriteDirective(trimmed);
    if (writeDir) {
      detected = writeDir;
      continue;
    }

    const heading = matchHeadingPath(trimmed);
    if (heading) {
      detected = heading;
      continue;
    }

    const listOrLabel = matchListOrLabelPath(trimmed);
    if (listOrLabel) {
      detected = listOrLabel;
    }
  }

  return detected;
}

export function normalizeFileContent(content: string): string {
  return `${content.replace(/\r\n/g, "\n").trimEnd()}\n`;
}

export function parseMarkdownFiles(rawText: string): FileBlock[] {
  const lines = rawText.replace(/\r\n/g, "\n").split("\n");
  const files: FileBlock[] = [];

  let currentPath: string | null = null;
  let currentLang = "";
  let currentLines: string[] = [];
  let inFence = false;
  let blockIdx = 0;

  for (const line of lines) {
    const trimmed = line.trim();

    if (inFence) {
      if (/^```\s*$/.test(trimmed)) {
        if (currentPath) {
          files.push({
            index: blockIdx,
            relativePath: currentPath,
            content: currentLines.join("\n"),
            language: currentLang,
          });
          blockIdx += 1;
        }
        inFence = false;
        currentPath = null;
        currentLang = "";
        currentLines = [];
      } else if (currentPath) {
        currentLines.push(line);
      }
      continue;
    }

    if (/^```/.test(trimmed)) {
      inFence = true;
      currentLang = trimmed.slice(3).trim().toLowerCase();
      currentLines = [];
      continue;
    }

    if (trimmed === "IGNORE_PREV") {
      if (files.length > 0 && currentPath === null) {
        files.pop();
      }
      currentPath = null;
      currentLines = [];
      continue;
    }

    const writeDir = matchWriteDirective(trimmed);
    if (writeDir) {
      currentPath = writeDir;
      currentLines = [];
      continue;
    }

    if (/^={3,}\s*FILE:/.test(trimmed)) {
      currentPath = matchFileBanner(trimmed);
      currentLines = [];
      continue;
    }

    if (/^#{1,6}\s+/.test(trimmed)) {
      currentPath = matchHeadingPath(trimmed);
      currentLines = [];
      continue;
    }

    const listLabel = matchListOrLabelPath(trimmed);
    if (listLabel) {
      currentPath = listLabel;
      currentLines = [];
    }
  }

  return files;
}
