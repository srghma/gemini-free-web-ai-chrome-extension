import { assertNever } from "../core/asserts";
import { type Option, Option_bind, Option_isSome, Option_none, Option_some } from "../core/types";
import { detectExecLang } from "./langDetect";
import {
  extractPathFromLines,
  matchFileBanner,
  matchWriteDirective,
} from "./mdExtractor";
import { callsFromData } from "./toolCalls/jsonProviders";
import { matchBracket, parseJsonLenient } from "./toolCalls/jsonScan";

export type Directive =
  | { t: "cd"; path: string }
  | { t: "delete"; path: string }
  | { t: "write"; path: string }
  | { t: "execute"; timeout: string }
  | { t: "ignore_prev" };

export type ResponseToken =
  | { t: "prose_line"; text: string }
  | { t: "directive"; directive: Directive; rawLine: string }
  | {
      t: "code_block";
      id: string;
      source: "fenced" | "tool_calls";
      language: string;
      code: string;
      closed: boolean;
      raw: string;
      detectedPath: string | null;
    }
  | {
      t: "xml_command";
      id: string;
      kind: "execute" | "write";
      language: string;
      code: string;
      timeout: string;
      path: string;
      raw: string;
    };

export type ResponseSegment =
  | { kind: "prose"; id: string; text: string }
  | {
      kind: "code";
      id: string;
      language: string;
      code: string;
      closed: boolean;
      raw: string;
      detectedPath: string | null;
    };

const DEFAULT_COMMAND_TIMEOUT = "1h";

const CD_SPACE_RE = /^CD\s+['"]?([^'"\r\n]+?)['"]?$/i;
const DELETE_RE = /^DELETE\s+['"]?([^\s'"`\r\n]+)['"]?$/i;
const WRITE_SIMPLE_RE = /^WRITE(?:\s+TO)?\s+['"]?([^\s'"`\r\n]+)['"]?$/i;
const EXEC_TRIGGER_RE = /^EXECUTE(?:\(timeout=([0-9]+(?:\.[0-9]+)?[smhd]?)\))?$/i;

const XML_EXEC_SINGLE_RE =
  /^[ \t]*<EXECUTE(?:\s+([^>]*?))?\s*>(.*)<\/EXECUTE\s*>[ \t]*$/i;
const XML_WRITE_SINGLE_RE = /^[ \t]*<WRITE\s+([^\s>]+?)\s*>(.*)<\/WRITE\s*>[ \t]*$/i;
const XML_EXEC_OPEN_RE = /^[ \t]*<EXECUTE(?:\s+([^>]*?))?\s*>[ \t]*$/i;
const XML_EXEC_CLOSE_RE = /^[ \t]*<\/EXECUTE\s*>[ \t]*$/i;
const XML_WRITE_OPEN_RE = /^[ \t]*<WRITE\s+([^\s>]+?)\s*>[ \t]*$/i;
const XML_CODEBLOCK_SINGLE_RE =
  /^[ \t]*<CodeBlock(?:\s+([^>]*?))?\s*>(.*)<\/CodeBlock\s*>[ \t]*$/i;
const XML_CODEBLOCK_OPEN_RE = /^[ \t]*<CodeBlock(?:\s+([^>]*?))?\s*>[ \t]*$/i;
const XML_CODEBLOCK_CLOSE_RE = /^[ \t]*<\/CodeBlock\s*>[ \t]*$/i;
const XML_DELETE_RE = /^[ \t]*<DELETE>([^<]+?)<\/DELETE>[ \t]*$/i;
const XML_CD_RE = /^[ \t]*<CD>([^<]+?)<\/CD>[ \t]*$/i;
const DOC_FENCE_LANGS = new Set(["md", "markdown", "xml", "html"]);

interface ExecuteTagAttrs {
  readonly timeout: string;
  readonly lang: Option<string>;
}

function stripAttrQuotes(raw: string): string {
  return raw.replace(/^["']|["']$/g, "").trim();
}

function parseExecuteTagAttrs(rawAttrs?: string): ExecuteTagAttrs {
  if (!rawAttrs || !rawAttrs.trim()) {
    return { timeout: DEFAULT_COMMAND_TIMEOUT, lang: Option_none };
  }
  let timeout = DEFAULT_COMMAND_TIMEOUT;
  let lang: Option<string> = Option_none;
  for (const token of rawAttrs.trim().split(/\s+/)) {
    const mTimeout = token.match(/^timeout=(.+)$/i);
    if (mTimeout?.[1]) {
      timeout = stripAttrQuotes(mTimeout[1]) || DEFAULT_COMMAND_TIMEOUT;
      continue;
    }
    const mLang = token.match(/^(?:lang|language)=(.+)$/i);
    if (mLang?.[1]) {
      const v = stripAttrQuotes(mLang[1]).toLowerCase();
      if (v) lang = Option_some(v);
      continue;
    }
    if (/^[a-zA-Z0-9_-]+$/.test(token)) {
      lang = Option_some(token.toLowerCase());
    }
  }
  return { timeout, lang };
}

interface CodeBlockTagAttrs {
  readonly lang: Option<string>;
  readonly path: Option<string>;
}

function parseCodeBlockTagAttrs(rawAttrs?: string): CodeBlockTagAttrs {
  if (!rawAttrs || !rawAttrs.trim()) {
    return { lang: Option_none, path: Option_none };
  }
  let lang: Option<string> = Option_none;
  let path: Option<string> = Option_none;
  for (const token of rawAttrs.trim().split(/\s+/)) {
    const mLang = token.match(/^(?:language|lang)=(.+)$/i);
    if (mLang?.[1]) {
      const v = stripAttrQuotes(mLang[1]).toLowerCase();
      if (v) lang = Option_some(v);
      continue;
    }
    const mPath = token.match(/^(?:path|file|filename)=(.+)$/i);
    if (mPath?.[1]) {
      const v = stripAttrQuotes(mPath[1]);
      if (v) path = Option_some(v);
    }
  }
  return { lang, path };
}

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

function isToolCallJson(candidate: string): boolean {
  return Option_isSome(
    Option_bind(parseJsonLenient(candidate), (parsed) => callsFromData(parsed, new Set())),
  );
}

function normalizeFenceLang(raw: string): string {
  const norm = raw.trim().toLowerCase();
  return norm === "text" || norm === "txt" ? "" : norm;
}

function extractXmlPayload(
  tag: "EXECUTE" | "WRITE",
  bodyLines: readonly string[],
  explicitLang: Option<string> = Option_none,
  outerFenceLang = "",
): { language: string; code: string } {
  let innerLang = "";
  let code = bodyLines.join("\n").trim();

  const firstNonEmptyIdx = bodyLines.findIndex((l) => l.trim().length > 0);
  if (firstNonEmptyIdx >= 0) {
    const firstTrimmed = (bodyLines[firstNonEmptyIdx] ?? "").trim();
    if (firstTrimmed.startsWith("```")) {
      const fenceTag = firstTrimmed.slice(3).trim().toLowerCase();
      let lastNonEmptyIdx = bodyLines.length - 1;
      while (lastNonEmptyIdx > firstNonEmptyIdx && !(bodyLines[lastNonEmptyIdx] ?? "").trim()) {
        lastNonEmptyIdx -= 1;
      }
      const lastTrimmed = (bodyLines[lastNonEmptyIdx] ?? "").trim();
      if (lastNonEmptyIdx > firstNonEmptyIdx && /^```\s*$/.test(lastTrimmed)) {
        innerLang = fenceTag;
        code = bodyLines.slice(firstNonEmptyIdx + 1, lastNonEmptyIdx).join("\n").trim();
      }
    }
  }

  if (tag === "WRITE") {
    return { language: innerLang || "text", code };
  }

  const preferred = Option_isSome(explicitLang)
    ? explicitLang.v
    : normalizeFenceLang(innerLang) || normalizeFenceLang(outerFenceLang) || detectExecLang(code);
  return { language: preferred, code };
}

function parseDirectiveLine(trimmed: string): Option<Directive> {
  if (!trimmed) return Option_none;
  if (trimmed === "IGNORE_PREV") return Option_some({ t: "ignore_prev" });

  const mXmlDel = trimmed.match(XML_DELETE_RE);
  if (mXmlDel?.[1]) return Option_some({ t: "delete", path: mXmlDel[1].trim() });

  const mXmlCd = trimmed.match(XML_CD_RE);
  if (mXmlCd?.[1]) return Option_some({ t: "cd", path: mXmlCd[1].trim() });

  const mCd = trimmed.match(CD_SPACE_RE);
  if (mCd?.[1]) return Option_some({ t: "cd", path: mCd[1].trim() });

  const mDel = trimmed.match(DELETE_RE);
  if (mDel?.[1]) return Option_some({ t: "delete", path: mDel[1].trim() });

  const mWrite = trimmed.match(WRITE_SIMPLE_RE);
  if (mWrite?.[1]) return Option_some({ t: "write", path: mWrite[1].trim() });

  const mExec = trimmed.match(EXEC_TRIGGER_RE);
  if (mExec) return Option_some({ t: "execute", timeout: mExec[1] || DEFAULT_COMMAND_TIMEOUT });

  return Option_none;
}

type InlineCloseSnap = {
  bodyLen: number;
  lineIdx: number;
  lead: string;
};

type ScannerMode =
  | { t: "top" }
  | { t: "fence"; fenceLang: string; startOffset: number; lines: string[] }
  | {
      t: "xml";
      tag: "EXECUTE" | "WRITE";
      timeout: string;
      explicitLang: Option<string>;
      writePath: string;
      startOffset: number;
      body: string[];
      inBodyFence: boolean;
      tentativeClose: Option<InlineCloseSnap>;
    }
  | {
      t: "codeblock";
      language: Option<string>;
      path: Option<string>;
      startOffset: number;
      body: string[];
    };

/**
 * Single-pass linear scanner producing an algebraic `ResponseToken[]` stream.
 * Handles fenced blocks, fenceless `tool_calls` JSON, XML-tag blocks, and
 * markdown directives in one O(N) pass without intermediate string rewriting.
 */
export function scanResponseTokens(rawText: string, turnId = "seg"): ResponseToken[] {
  if (!rawText) return [];
  const normalized = rawText.replace(/\r\n/g, "\n");
  const lines = normalized.split("\n");
  const lineOffsets: number[] = [];
  let off = 0;
  for (const line of lines) {
    lineOffsets.push(off);
    off += line.length + 1;
  }

  const tokens: ResponseToken[] = [];
  let recentProse: string[] = [];
  let mode: ScannerMode = { t: "top" };
  let blockIdx = 0;

  const tryConsumeJsonBlock = (
    startLineIdx: number,
    rawStartOffset: number,
    requireToolCallShape: boolean,
  ): number | null => {
    const line = lines[startLineIdx] ?? "";
    const leadingWs = line.length - line.trimStart().length;
    const startChar = line.trimStart().charAt(0);
    if (startChar !== "[" && startChar !== "{") return null;

    const jsonStartOffset = (lineOffsets[startLineIdx] ?? 0) + leadingWs;
    const endOffset = matchBracket(normalized, jsonStartOffset);
    if (!Option_isSome(endOffset)) return null;

    const code = normalized.slice(jsonStartOffset, endOffset.v + 1);
    if (requireToolCallShape && !isToolCallJson(code)) return null;

    tokens.push({
      t: "code_block",
      id: `${turnId}_c_${blockIdx++}`,
      source: "tool_calls",
      language: "tool_calls",
      code,
      closed: true,
      raw: normalized.slice(rawStartOffset, endOffset.v + 1),
      detectedPath: null,
    });
    recentProse = [];

    let lastLineIdx = startLineIdx;
    while (
      lastLineIdx + 1 < lines.length &&
      (lineOffsets[lastLineIdx + 1] ?? normalized.length) <= endOffset.v
    ) {
      lastLineIdx += 1;
    }
    return lastLineIdx;
  };

  const emitXmlCommand = (
    tag: "EXECUTE" | "WRITE",
    timeout: string,
    explicitLang: Option<string>,
    outerFenceLang: string,
    writePath: string,
    body: readonly string[],
    raw: string,
  ): void => {
    const { language, code } = extractXmlPayload(tag, body, explicitLang, outerFenceLang);
    tokens.push({
      t: "xml_command",
      id: `${turnId}_c_${blockIdx++}`,
      kind: tag === "EXECUTE" ? "execute" : "write",
      language,
      code,
      timeout: tag === "EXECUTE" ? timeout : "10s",
      path: tag === "WRITE" ? writePath : "",
      raw,
    });
    recentProse = [];
  };

  const emitCodeBlockTag = (
    language: Option<string>,
    path: Option<string>,
    bodyLines: readonly string[],
    closed: boolean,
    raw: string,
  ): void => {
    const code = bodyLines.join("\n").trim();
    const resolvedLang = Option_isSome(language) ? language.v : detectExecLang(code);
    const detectedPath = Option_isSome(path)
      ? path.v
      : extractPathFromLines(recentProse) ?? detectCommentPath(code);
    tokens.push({
      t: "code_block",
      id: `${turnId}_c_${blockIdx++}`,
      source: "fenced",
      language: resolvedLang,
      code,
      closed,
      raw,
      detectedPath,
    });
    recentProse = [];
  };

  const tryEmitFencedXmlExecute = (
    fenceLang: string,
    bodyLines: readonly string[],
    raw: string,
  ): boolean => {
    if (DOC_FENCE_LANGS.has(fenceLang)) return false;
    let start = 0;
    while (start < bodyLines.length && !(bodyLines[start] ?? "").trim()) start += 1;
    let end = bodyLines.length - 1;
    while (end >= start && !(bodyLines[end] ?? "").trim()) end -= 1;
    if (start > end) return false;
    const sliced = bodyLines.slice(start, end + 1);
    if (sliced.length === 1) {
      const mSingle = (sliced[0] ?? "").match(XML_EXEC_SINGLE_RE);
      if (!mSingle) return false;
      const attrs = parseExecuteTagAttrs(mSingle[1]);
      emitXmlCommand("EXECUTE", attrs.timeout, attrs.lang, fenceLang, "", [mSingle[2] ?? ""], raw);
      return true;
    }
    const mOpen = (sliced[0] ?? "").match(XML_EXEC_OPEN_RE);
    const isClose = XML_EXEC_CLOSE_RE.test(sliced[sliced.length - 1] ?? "");
    if (!mOpen || !isClose) return false;
    const attrs = parseExecuteTagAttrs(mOpen[1]);
    emitXmlCommand(
      "EXECUTE",
      attrs.timeout,
      attrs.lang,
      fenceLang,
      "",
      sliced.slice(1, -1),
      raw,
    );
    return true;
  };

  for (let i = 0; i < lines.length; i += 1) {
    const line = lines[i] ?? "";
    const trimmed = line.trim();

    if (mode.t === "fence") {
      if (/^```\s*$/.test(trimmed)) {
        const rawEnd = (lineOffsets[i] ?? normalized.length) + line.length;
        const rawBlock = normalized.slice(mode.startOffset, rawEnd);
        if (!tryEmitFencedXmlExecute(mode.fenceLang, mode.lines, rawBlock)) {
          const code = mode.lines.join("\n");
          const detectedPath = extractPathFromLines(recentProse) ?? detectCommentPath(code);
          tokens.push({
            t: "code_block",
            id: `${turnId}_c_${blockIdx++}`,
            source: "fenced",
            language: mode.fenceLang,
            code,
            closed: true,
            raw: rawBlock,
            detectedPath,
          });
          recentProse = [];
        }
        mode = { t: "top" };
      } else {
        mode.lines.push(line);
      }
      continue;
    }

    if (mode.t === "xml") {
      if (/^\s*```/.test(line)) {
        mode.inBodyFence = !mode.inBodyFence;
        mode.body.push(line);
        continue;
      }
      if (!mode.inBodyFence) {
        const closeTag: "EXECUTE" | "WRITE" = mode.tag;
        const standaloneCloseRe: RegExp = new RegExp(`^[ \\t]*<\\/${closeTag}\\s*>[ \\t]*$`, "i");
        if (standaloneCloseRe.test(line)) {
          const rawEnd = (lineOffsets[i] ?? normalized.length) + line.length;
          emitXmlCommand(
            mode.tag,
            mode.timeout,
            mode.explicitLang,
            "",
            mode.writePath,
            mode.body,
            normalized.slice(mode.startOffset, rawEnd),
          );
          mode = { t: "top" };
          continue;
        }

        const inlineCloseRe = new RegExp(`^(.*?)<\\/${closeTag}\\s*>[ \\t]*$`, "i");
        const mInline = line.match(inlineCloseRe);
        if (mInline && !Option_isSome(mode.tentativeClose)) {
          mode.tentativeClose = Option_some({
            bodyLen: mode.body.length,
            lineIdx: i,
            lead: mInline[1] ?? "",
          });
          mode.body.push(line);
          continue;
        }

        if (XML_EXEC_OPEN_RE.test(line) || XML_WRITE_OPEN_RE.test(line)) {
          if (Option_isSome(mode.tentativeClose)) {
            const snap = mode.tentativeClose.v;
            const finalizedBody = mode.body.slice(0, snap.bodyLen);
            if (snap.lead.length > 0) finalizedBody.push(snap.lead);
            const closeLine = lines[snap.lineIdx] ?? "";
            const rawEnd = (lineOffsets[snap.lineIdx] ?? normalized.length) + closeLine.length;
            emitXmlCommand(
              mode.tag,
              mode.timeout,
              mode.explicitLang,
              "",
              mode.writePath,
              finalizedBody,
              normalized.slice(mode.startOffset, rawEnd),
            );
            mode = { t: "top" };
            i = snap.lineIdx;
            continue;
          }
          // Unclosed XML wrapper interrupted by another open tag: flush body as prose lines.
          for (const b of mode.body) {
            tokens.push({ t: "prose_line", text: b });
            recentProse.push(b);
          }
          mode = { t: "top" };
          // Fall through to parse current line in top mode.
        } else {
          mode.body.push(line);
          continue;
        }
      } else {
        mode.body.push(line);
        continue;
      }
    }

    if (mode.t === "codeblock") {
      if (XML_CODEBLOCK_CLOSE_RE.test(line)) {
        const rawEnd = (lineOffsets[i] ?? normalized.length) + line.length;
        emitCodeBlockTag(
          mode.language,
          mode.path,
          mode.body,
          true,
          normalized.slice(mode.startOffset, rawEnd),
        );
        mode = { t: "top" };
      } else {
        mode.body.push(line);
      }
      continue;
    }

    if (trimmed.startsWith("```")) {
      mode = {
        t: "fence",
        fenceLang: trimmed.slice(3).trim().toLowerCase(),
        startOffset: lineOffsets[i] ?? 0,
        lines: [],
      };
      continue;
    }

    if (/^tool_calls\s*:?$/i.test(trimmed)) {
      let nextIdx = i + 1;
      while (nextIdx < lines.length && !(lines[nextIdx] ?? "").trim()) {
        nextIdx += 1;
      }
      if (nextIdx < lines.length) {
        const consumedTo = tryConsumeJsonBlock(nextIdx, lineOffsets[i] ?? 0, false);
        if (consumedTo !== null) {
          i = consumedTo;
          continue;
        }
      }
    }

    if (trimmed.startsWith("[") || trimmed.startsWith("{")) {
      const consumedTo = tryConsumeJsonBlock(i, lineOffsets[i] ?? 0, true);
      if (consumedTo !== null) {
        i = consumedTo;
        continue;
      }
    }

    const mExecSingle = line.match(XML_EXEC_SINGLE_RE);
    if (mExecSingle) {
      const attrs = parseExecuteTagAttrs(mExecSingle[1]);
      emitXmlCommand(
        "EXECUTE",
        attrs.timeout,
        attrs.lang,
        "",
        "",
        [mExecSingle[2] ?? ""],
        line,
      );
      continue;
    }

    const mWriteSingle = line.match(XML_WRITE_SINGLE_RE);
    if (mWriteSingle?.[1]) {
      emitXmlCommand(
        "WRITE",
        "10s",
        Option_none,
        "",
        mWriteSingle[1],
        [mWriteSingle[2] ?? ""],
        line,
      );
      continue;
    }

    const mExecOpen: RegExpMatchArray | null = line.match(XML_EXEC_OPEN_RE);
    if (mExecOpen) {
      const attrs = parseExecuteTagAttrs(mExecOpen[1]);
      mode = {
        t: "xml",
        tag: "EXECUTE",
        timeout: attrs.timeout,
        explicitLang: attrs.lang,
        writePath: "",
        startOffset: lineOffsets[i] ?? 0,
        body: [],
        inBodyFence: false,
        tentativeClose: Option_none,
      };
      continue;
    }

    const mCodeBlockSingle = line.match(XML_CODEBLOCK_SINGLE_RE);
    if (mCodeBlockSingle) {
      const attrs = parseCodeBlockTagAttrs(mCodeBlockSingle[1]);
      emitCodeBlockTag(attrs.lang, attrs.path, [mCodeBlockSingle[2] ?? ""], true, line);
      continue;
    }

    const mCodeBlockOpen = line.match(XML_CODEBLOCK_OPEN_RE);
    if (mCodeBlockOpen) {
      const attrs = parseCodeBlockTagAttrs(mCodeBlockOpen[1]);
      mode = {
        t: "codeblock",
        language: attrs.lang,
        path: attrs.path,
        startOffset: lineOffsets[i] ?? 0,
        body: [],
      };
      continue;
    }

    const mWriteOpen: RegExpMatchArray | null = line.match(XML_WRITE_OPEN_RE);
    if (mWriteOpen?.[1]) {
      mode = {
        t: "xml",
        tag: "WRITE",
        timeout: "10s",
        explicitLang: Option_none,
        writePath: mWriteOpen[1],
        startOffset: lineOffsets[i] ?? 0,
        body: [],
        inBodyFence: false,
        tentativeClose: Option_none,
      };
      continue;
    }

    const directive = parseDirectiveLine(trimmed);
    if (Option_isSome(directive)) {
      tokens.push({ t: "directive", directive: directive.v, rawLine: line });
      recentProse.push(line);
      continue;
    }

    tokens.push({ t: "prose_line", text: line });
    recentProse.push(line);
  }

  if (mode.t === "codeblock") {
    emitCodeBlockTag(
      mode.language,
      mode.path,
      mode.body,
      false,
      normalized.slice(mode.startOffset),
    );
  } else if (mode.t === "fence") {
    const code = mode.lines.join("\n");
    const detectedPath = extractPathFromLines(recentProse) ?? detectCommentPath(code);
    tokens.push({
      t: "code_block",
      id: `${turnId}_c_${blockIdx++}`,
      source: "fenced",
      language: mode.fenceLang,
      code,
      closed: false,
      raw: normalized.slice(mode.startOffset),
      detectedPath,
    });
  } else if (mode.t === "xml") {
    if (Option_isSome(mode.tentativeClose)) {
      const snap = mode.tentativeClose.v;
      const finalizedBody = mode.body.slice(0, snap.bodyLen);
      if (snap.lead.length > 0) finalizedBody.push(snap.lead);
      const closeLine = lines[snap.lineIdx] ?? "";
      const rawEnd = (lineOffsets[snap.lineIdx] ?? normalized.length) + closeLine.length;
      emitXmlCommand(
        mode.tag,
        mode.timeout,
        mode.explicitLang,
        "",
        mode.writePath,
        finalizedBody,
        normalized.slice(mode.startOffset, rawEnd),
      );
      for (let j = snap.lineIdx + 1; j < lines.length; j += 1) {
        const trailing = lines[j] ?? "";
        const d = parseDirectiveLine(trailing.trim());
        if (Option_isSome(d)) {
          tokens.push({ t: "directive", directive: d.v, rawLine: trailing });
        } else {
          tokens.push({ t: "prose_line", text: trailing });
        }
      }
    } else {
      for (const b of mode.body) {
        tokens.push({ t: "prose_line", text: b });
      }
    }
  }

  return tokens;
}

export function tokensToResponseSegments(
  tokens: readonly ResponseToken[],
  turnId = "seg",
): ResponseSegment[] {
  const segments: ResponseSegment[] = [];
  let proseLines: string[] = [];
  let proseIdx = 0;

  const flushProse = () => {
    const text = proseLines.join("\n").trim();
    if (text) {
      segments.push({ kind: "prose", id: `${turnId}_p_${proseIdx++}`, text });
    }
    proseLines = [];
  };

  for (const tok of tokens) {
    switch (tok.t) {
      case "prose_line":
        proseLines.push(tok.text);
        break;
      case "directive":
        proseLines.push(tok.rawLine);
        break;
      case "code_block":
        flushProse();
        segments.push({
          kind: "code",
          id: tok.id,
          language: tok.language,
          code: tok.code,
          closed: tok.closed,
          raw: tok.raw,
          detectedPath: tok.detectedPath,
        });
        break;
      case "xml_command":
        flushProse();
        segments.push({
          kind: "code",
          id: tok.id,
          language: tok.language,
          code: tok.code,
          closed: true,
          raw: tok.raw,
          detectedPath: tok.kind === "write" ? tok.path : null,
        });
        break;
      default:
        assertNever(tok);
    }
  }
  flushProse();
  return segments;
}

export function scanResponseBlocks(rawText: string, turnId = "seg"): ResponseSegment[] {
  return tokensToResponseSegments(scanResponseTokens(rawText, turnId), turnId);
}
