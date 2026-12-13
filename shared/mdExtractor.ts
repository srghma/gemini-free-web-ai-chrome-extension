import { assertNever } from "../core/asserts";
import { type Option, Option_isSome, Option_none, Option_some } from "../core/types";
import { type ResponseToken, scanResponseTokens } from "./responseBlocks";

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

function matchProsePath(trimmed: string): Option<string> {
  if (!trimmed) return Option_none;

  const banner = matchFileBanner(trimmed);
  if (banner) return Option_some(banner);

  const writeDir = matchWriteDirective(trimmed);
  if (writeDir) return Option_some(writeDir);

  const heading = matchHeadingPath(trimmed);
  if (heading) return Option_some(heading);

  const listOrLabel = matchListOrLabelPath(trimmed);
  if (listOrLabel) return Option_some(listOrLabel);

  return Option_none;
}

export function extractPathFromLines(lines: string[]): string | null {
  let detected: string | null = null;
  for (const rawLine of lines) {
    const found = matchProsePath(rawLine.trim());
    if (Option_isSome(found)) detected = found.v;
  }
  return detected;
}

export function normalizeFileContent(content: string): string {
  return `${content.replace(/\r\n/g, "\n").trimEnd()}\n`;
}

export function parseMarkdownFilesFromTokens(tokens: readonly ResponseToken[]): FileBlock[] {
  const files: FileBlock[] = [];
  let pendingPath: Option<string> = Option_none;

  for (const tok of tokens) {
    switch (tok.t) {
      case "prose_line": {
        const found = matchProsePath(tok.text.trim());
        if (Option_isSome(found)) pendingPath = found;
        break;
      }
      case "directive": {
        const d = tok.directive;
        if (d.t === "ignore_prev") {
          if (files.length > 0 && !Option_isSome(pendingPath)) {
            files.pop();
          }
          pendingPath = Option_none;
        } else if (d.t === "write") {
          const valid =
            isLooksLikePath(d.path) || d.path.includes("/") || d.path.includes(".")
              ? Option_some(d.path)
              : Option_none;
          pendingPath = valid;
        }
        break;
      }
      case "code_block": {
        if (tok.source === "fenced" && tok.closed) {
          if (Option_isSome(pendingPath)) {
            files.push({
              index: files.length,
              relativePath: pendingPath.v,
              content: tok.code,
              language: tok.language,
            });
          }
          pendingPath = Option_none;
        }
        break;
      }
      case "xml_command": {
        if (tok.kind === "write" && tok.path) {
          files.push({
            index: files.length,
            relativePath: tok.path,
            content: tok.code,
            language: tok.language,
          });
          pendingPath = Option_none;
        }
        break;
      }
      default:
        assertNever(tok);
    }
  }

  return files;
}

export function parseMarkdownFiles(rawText: string): FileBlock[] {
  return parseMarkdownFilesFromTokens(scanResponseTokens(rawText));
}
