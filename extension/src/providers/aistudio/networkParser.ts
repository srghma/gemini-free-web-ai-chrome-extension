import { type Option, Option_isSome, Option_none, Option_some } from "@core/types";
import { matchBracket, parseJsonSafe } from "../../shared/toolCalls/jsonScan";
import type { ExtractedTurn } from "../../types";

interface DecodedToolCall {
  readonly id?: string;
  readonly type: "function";
  readonly function: {
    readonly name: string;
    readonly arguments: string;
  };
}

function decodeJspbValue(val: unknown): unknown {
  if (!Array.isArray(val)) return val ?? null;
  if (val[0] !== null && val[0] !== undefined) return null;
  if (typeof val[1] === "number") return val[1];
  if (typeof val[2] === "string") return val[2];
  if (typeof val[3] === "boolean") return val[3];
  if (Array.isArray(val[4])) return decodeJspbStruct(val[4]);
  if (Array.isArray(val[5])) {
    const items = val[5][0];
    return Array.isArray(items) ? items.map(decodeJspbValue) : [];
  }
  return null;
}

function decodeJspbStruct(structArr: unknown): Record<string, unknown> {
  const out: Record<string, unknown> = {};
  const fields = Array.isArray(structArr) && Array.isArray(structArr[0]) ? structArr[0] : [];
  for (const entry of fields) {
    if (Array.isArray(entry) && typeof entry[0] === "string") {
      out[entry[0]] = decodeJspbValue(entry[1]);
    }
  }
  return out;
}

function decodeFunctionCallPart(part: unknown[]): Option<DecodedToolCall> {
  const fc = part[10];
  if (!Array.isArray(fc) || typeof fc[0] !== "string" || !fc[0]) return Option_none;
  const name = fc[0];
  const args = fc[1] ? decodeJspbStruct(fc[1]) : {};
  const id = typeof fc[2] === "string" && fc[2] ? fc[2] : undefined;
  return Option_some({
    ...(id ? { id } : {}),
    type: "function",
    function: { name, arguments: JSON.stringify(args) },
  });
}

function formatCandidate(text: string, calls: readonly DecodedToolCall[]): string {
  if (calls.length === 0) return text;
  const fence = `\`\`\`tool_calls\n${JSON.stringify(calls)}\n\`\`\``;
  return text.trim().length > 0 ? `${text}\n\n${fence}` : fence;
}

function walkModelContents(
  node: unknown,
  candidateTexts: Map<number, string>,
  candidateCalls: Map<number, DecodedToolCall[]>,
  fallbackCandidateIdx = 0
): void {
  if (!Array.isArray(node)) return;

  if (node[1] === "model" && Array.isArray(node[0])) {
    const cIdx = typeof node[4] === "number" ? node[4] : fallbackCandidateIdx;
    for (const part of node[0]) {
      if (!Array.isArray(part)) continue;
      if (typeof part[1] === "string" && part[1].length > 0) {
        candidateTexts.set(cIdx, (candidateTexts.get(cIdx) || "") + part[1]);
      }
      const fc = decodeFunctionCallPart(part);
      if (Option_isSome(fc)) {
        const list = candidateCalls.get(cIdx) ?? [];
        list.push(fc.v);
        candidateCalls.set(cIdx, list);
      }
    }
    return;
  }

  for (const child of node) {
    if (Array.isArray(child)) {
      walkModelContents(child, candidateTexts, candidateCalls, fallbackCandidateIdx);
    }
  }
}

function collectCandidates(
  candidateTexts: ReadonlyMap<number, string>,
  candidateCalls: ReadonlyMap<number, readonly DecodedToolCall[]>
): string[] {
  const indices = Array.from(new Set([...candidateTexts.keys(), ...candidateCalls.keys()])).sort(
    (a, b) => a - b
  );
  return indices
    .map((idx) => formatCandidate(candidateTexts.get(idx) ?? "", candidateCalls.get(idx) ?? []))
    .filter((t) => t.trim().length > 0);
}

function unescapeJsonStringLiteral(rawEscaped: string): string {
  const parsed = parseJsonSafe(`"${rawEscaped}"`);
  return Option_isSome(parsed) && typeof parsed.v === "string" ? parsed.v : rawEscaped;
}

export function extractCandidatesFromClosureResponse(raw: string): string[] {
  if (!raw) return [];

  const candidateTexts = new Map<number, string>();
  const candidateCalls = new Map<number, DecodedToolCall[]>();

  const fullParsed = parseJsonSafe(raw);
  if (Option_isSome(fullParsed) && Array.isArray(fullParsed.v)) {
    walkModelContents(fullParsed.v, candidateTexts, candidateCalls);
    const decoded = collectCandidates(candidateTexts, candidateCalls);
    if (decoded.length > 0) return decoded;
  } else {
    // Streaming/partial Closure RPC frames may lack an outer closing `]`.
    for (let i = 0; i < raw.length; i += 1) {
      if (raw.charAt(i) !== "[") continue;
      const end = matchBracket(raw, i);
      if (!Option_isSome(end)) continue;
      const slice = raw.slice(i, end.v + 1);
      if (!slice.includes('"model"')) {
        i = end.v;
        continue;
      }
      const chunk = parseJsonSafe(slice);
      if (Option_isSome(chunk) && Array.isArray(chunk.v)) {
        walkModelContents(chunk.v, candidateTexts, candidateCalls);
        i = end.v;
      }
    }
    const partialDecoded = collectCandidates(candidateTexts, candidateCalls);
    if (partialDecoded.length > 0) return partialDecoded;
  }

  const chunkRegex =
    /\[(?:null|"[^"]*"),"((?:[^"\\]|\\.)*)"\]+\s*,\s*"model"(?:[^\]\n]*?,\s*(\d+))?/g;

  for (const match of raw.matchAll(chunkRegex)) {
    const rawMatched = match[1];
    if (!rawMatched) continue;
    const text = unescapeJsonStringLiteral(rawMatched);
    const cIdx = match[2] ? Number.parseInt(match[2], 10) : 0;
    candidateTexts.set(cIdx, (candidateTexts.get(cIdx) || "") + text);
  }

  if (candidateTexts.size > 0) {
    return Array.from(candidateTexts.values()).filter((t) => t.trim().length > 0);
  }

  const allRegex = /\[null,"((?:[^"\\]|\\.)*)"/g;
  const parts: string[] = [];
  for (const match of raw.matchAll(allRegex)) {
    const m = match[1];
    if (m) parts.push(unescapeJsonStringLiteral(m));
  }

  const combined = parts.join("");
  return combined.trim().length > 0 ? [combined] : [];
}

export function extractTextFromClosureResponse(raw: string): string {
  return extractCandidatesFromClosureResponse(raw)[0] ?? "";
}

export function parseTurnsFromRequest(rawRequest: unknown): ExtractedTurn[] {
  if (!Array.isArray(rawRequest)) return [];
  const rawContents = rawRequest[1];
  if (!Array.isArray(rawContents)) return [];

  return rawContents.flatMap((item, i): ExtractedTurn[] => {
    if (!Array.isArray(item)) return [];
    const rawParts = item[0];
    const role = item[1] === "model" ? "ai_chat" : "user";

    let text = "";
    const calls: DecodedToolCall[] = [];
    if (Array.isArray(rawParts)) {
      for (const p of rawParts) {
        if (!Array.isArray(p)) continue;
        if (typeof p[1] === "string") text += p[1];
        const fc = decodeFunctionCallPart(p);
        if (Option_isSome(fc)) calls.push(fc.v);
      }
    }

    const combined = formatCandidate(text, calls);
    if (!combined) return [];
    return [
      {
        id: `from_aistudio_network_parser_${i}`,
        type: role,
        status: "completed",
        userContent: role === "user" ? combined : undefined,
        chatContent: role === "ai_chat" ? combined : undefined,
        codeBlocks: [],
      },
    ];
  });
}
