import type { ExtractedTurn } from "../../types";

function isResponseContentPath(path: string, fragmentTypes: Map<string, string>): boolean {
  if (!path) return false;
  if (path === "response/content" || path === "/response/content") return true;
  const fragMatch = path.match(/^\/?response\/fragments\/(-?\d+)\/content$/);
  if (fragMatch?.[1]) {
    const fType = fragmentTypes.get(fragMatch[1]);
    return fType !== "THINK";
  }
  return false;
}

export function extractDeepSeekTextFromSse(raw: string): string {
  if (!raw) return "";

  let currentPath = "";
  const fragmentTypes = new Map<string, string>();
  const chunks: string[] = [];

  for (const rawLine of raw.split(/\r?\n/)) {
    const line = rawLine.trim();
    if (!line.startsWith("data:")) continue;
    const dataStr = line.slice(5).trim();
    if (!dataStr || dataStr === "[DONE]") continue;

    let parsed: unknown;
    try {
      parsed = JSON.parse(dataStr);
    } catch {
      continue;
    }

    if (!parsed || typeof parsed !== "object") continue;
    const obj = parsed as Record<string, unknown>;

    if (Array.isArray(obj.choices)) {
      const first = obj.choices[0] as Record<string, unknown> | undefined;
      const delta = first?.delta as Record<string, unknown> | undefined;
      if (typeof delta?.content === "string") {
        chunks.push(delta.content);
      }
      continue;
    }

    if (typeof obj.p === "string") {
      currentPath = obj.p;
    }

    if (
      (currentPath === "response/fragments" || currentPath === "/response/fragments") &&
      Array.isArray(obj.v)
    ) {
      obj.v.forEach((frag, idx) => {
        if (frag && typeof frag === "object") {
          const f = frag as Record<string, unknown>;
          if (typeof f.type === "string") {
            fragmentTypes.set(String(idx), f.type);
          }
          if (f.type !== "THINK" && typeof f.content === "string" && f.content) {
            chunks.push(f.content);
          }
        }
      });
      continue;
    }

    if (obj.v && typeof obj.v === "object" && !Array.isArray(obj.v)) {
      const vObj = obj.v as Record<string, unknown>;
      const resp = vObj.response as Record<string, unknown> | undefined;
      if (resp && Array.isArray(resp.fragments)) {
        resp.fragments.forEach((frag, idx) => {
          if (frag && typeof frag === "object") {
            const f = frag as Record<string, unknown>;
            if (typeof f.type === "string") {
              fragmentTypes.set(String(idx), f.type);
            }
            if (f.type !== "THINK" && typeof f.content === "string" && f.content) {
              chunks.push(f.content);
            }
          }
        });
      }
      continue;
    }

    if (typeof obj.v === "string") {
      const pathToCheck = typeof obj.p === "string" ? obj.p : currentPath;
      if (isResponseContentPath(pathToCheck, fragmentTypes)) {
        const op = typeof obj.o === "string" ? obj.o.toUpperCase() : "APPEND";
        if (op === "SET" && chunks.length > 0 && typeof obj.p === "string") {
          chunks.length = 0;
        }
        chunks.push(obj.v);
      }
    }
  }

  return chunks.join("");
}

export function parseDeepSeekRequestTurns(payload: unknown): ExtractedTurn[] {
  if (!payload || typeof payload !== "object") return [];
  const obj = payload as Record<string, unknown>;
  const prompt = typeof obj.prompt === "string" ? obj.prompt.trim() : "";
  if (!prompt) return [];
  return [
    {
      id: `ds_user_${Date.now()}`,
      type: "user",
      status: "completed",
      userContent: prompt,
      codeBlocks: [],
    },
  ];
}
