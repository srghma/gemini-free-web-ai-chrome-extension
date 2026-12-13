import { scanResponseBlocks } from "../../../../shared/responseBlocks";

export type MessageSegment =
  | { kind: "prose"; id: string; text: string }
  | {
      kind: "code";
      id: string;
      language: string;
      code: string;
      detectedPath: string | null;
    };

export function splitMarkdownSegments(rawText: string, turnId: string): MessageSegment[] {
  return scanResponseBlocks(rawText, turnId).map((seg) =>
    seg.kind === "prose"
      ? seg
      : {
          kind: "code",
          id: seg.id,
          language: seg.language || "text",
          code: seg.code,
          detectedPath: seg.detectedPath,
        },
  );
}
