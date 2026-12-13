import type { ExtractedTurn } from "../../types";

interface DecodedToolCall {
  id?: string;
  type: "function";
  function: {
    name: string;
    arguments: string;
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

function decodeFunctionCallPart(part: unknown[]): DecodedToolCall | null {
  const fc = part[10];
  if (!Array.isArray(fc) || typeof fc[0] !== "string" || !fc[0]) return null;
  const name = fc[0];
  const args = fc[1] ? decodeJspbStruct(fc[1]) : {};
  const id = typeof fc[2] === "string" && fc[2] ? fc[2] : undefined;
  return {
    ...(id ? { id } : {}),
    type: "function",
    function: { name, arguments: JSON.stringify(args) },
  };
}

function formatCandidate(text: string, calls: DecodedToolCall[]): string {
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
      if (fc) {
        const list = candidateCalls.get(cIdx) ?? [];
        list.push(fc);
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

function findClosingBracket(text: string, start: number): number {
  let depth = 0;
  let inString = false;
  let escaped = false;
  for (let i = start; i < text.length; i += 1) {
    const ch = text.charAt(i);
    if (inString) {
      if (escaped) escaped = false;
      else if (ch === "\\") escaped = true;
      else if (ch === '"') inString = false;
      continue;
    }
    if (ch === '"') {
      inString = true;
      continue;
    }
    if (ch === "[") depth += 1;
    else if (ch === "]") {
      depth -= 1;
      if (depth === 0) return i;
    }
  }
  return -1;
}

function collectCandidates(
  candidateTexts: Map<number, string>,
  candidateCalls: Map<number, DecodedToolCall[]>
): string[] {
  const indices = Array.from(new Set([...candidateTexts.keys(), ...candidateCalls.keys()])).sort(
    (a, b) => a - b
  );
  return indices
    .map((idx) => formatCandidate(candidateTexts.get(idx) ?? "", candidateCalls.get(idx) ?? []))
    .filter((t) => t.trim().length > 0);
}

export function extractCandidatesFromClosureResponse(raw: string): string[] {
  if (!raw) return [];

  const candidateTexts = new Map<number, string>();
  const candidateCalls = new Map<number, DecodedToolCall[]>();

  try {
    const parsed: unknown = JSON.parse(raw);
    if (Array.isArray(parsed)) {
      walkModelContents(parsed, candidateTexts, candidateCalls);
      const decoded = collectCandidates(candidateTexts, candidateCalls);
      if (decoded.length > 0) return decoded;
    }
  } catch {
    // Streaming/partial Closure RPC frames may lack an outer closing `]`.
    // Scan for complete balanced `[...]` blocks containing `"model"` so both
    // text and functionCall parts still decode mid-stream.
    for (let i = 0; i < raw.length; i += 1) {
      if (raw.charAt(i) !== "[") continue;
      const end = findClosingBracket(raw, i);
      if (end < 0) continue;
      const slice = raw.slice(i, end + 1);
      if (!slice.includes('"model"')) {
        i = end;
        continue;
      }
      try {
        const chunk: unknown = JSON.parse(slice);
        if (Array.isArray(chunk)) {
          walkModelContents(chunk, candidateTexts, candidateCalls);
          i = end;
        }
      } catch {
        // try inner `[`
      }
    }
    const partialDecoded = collectCandidates(candidateTexts, candidateCalls);
    if (partialDecoded.length > 0) return partialDecoded;
  }

  // Fallback regex for non-JSON fragments: [null, "text"]], "model", ..., candidateIndex]
  const chunkRegex =
    /\[(?:null|"[^"]*"),"((?:[^"\\]|\\.)*)"\]+\s*,\s*"model"(?:[^\]\n]*?,\s*(\d+))?/g;

  for (const match of raw.matchAll(chunkRegex)) {
    const rawMatched = match[1];
    if (!rawMatched) continue;
    let text = rawMatched;
    try {
      text = JSON.parse(`"${rawMatched}"`);
    } catch {
      text = rawMatched;
    }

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
    if (m) {
      try {
        parts.push(JSON.parse(`"${m}"`));
      } catch {
        parts.push(m);
      }
    }
  }

  const combined = parts.join("");
  return combined.trim().length > 0 ? [combined] : [];
}

export function extractTextFromClosureResponse(raw: string): string {
  const candidates = extractCandidatesFromClosureResponse(raw);
  return candidates[0] || "";
}

export function parseTurnsFromRequest(rawRequest: unknown): ExtractedTurn[] {
  if (!Array.isArray(rawRequest)) return [];
  const rawContents = rawRequest[1];
  if (!Array.isArray(rawContents)) return [];

  const turns: ExtractedTurn[] = [];

  for (let i = 0; i < rawContents.length; i++) {
    const item = rawContents[i];
    if (!Array.isArray(item)) continue;
    const rawParts = item[0];
    const role = item[1] === "model" ? "ai_chat" : "user";

    let text = "";
    const calls: DecodedToolCall[] = [];
    if (Array.isArray(rawParts)) {
      for (const p of rawParts) {
        if (!Array.isArray(p)) continue;
        if (typeof p[1] === "string") {
          text += p[1];
        }
        const fc = decodeFunctionCallPart(p);
        if (fc) calls.push(fc);
      }
    }

    const combined = formatCandidate(text, calls);
    if (combined) {
      turns.push({
        id: `net_turn_${i}`,
        type: role,
        status: "completed",
        userContent: role === "user" ? combined : undefined,
        chatContent: role === "ai_chat" ? combined : undefined,
        codeBlocks: [],
      });
    }
  }

  return turns;
}
