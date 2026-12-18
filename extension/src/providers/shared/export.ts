import type { ExtractedTurn, ProviderId } from "../../types";

export function buildDefaultExportJson(
  provider: ProviderId,
  title: string,
  model: string,
  turns: ExtractedTurn[]
): unknown {
  return { provider, title, model, turns };
}
