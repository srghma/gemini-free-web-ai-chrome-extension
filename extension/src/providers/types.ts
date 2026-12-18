import type { Except } from "@core/types";
import type { ExtractedTurn, PreferenceVoteData, PromptBoxStatus, ProviderId } from "../types";

export interface HeaderMount {
  container: HTMLElement;
  floating: boolean;
}

export type GenerationPolicy = {
  isCancelled(rawResponse: string): boolean;
  transientRecovery:
    | { kind: "unsupported" }
    | {
        kind: "supported";
        isTransient(rawResponse: string): boolean;
        continue(rawResponse: string, onProgress: (msg: string) => void): Promise<boolean>;
      };
};

export type PreferenceVoteCapability =
  | { kind: "unsupported" }
  | {
      kind: "supported";
      detect(): PreferenceVoteData | null;
    };

export type VariantSelectionCapability =
  | { kind: "unsupported" }
  | {
      kind: "supported";
      click(index: number): Promise<boolean>;
    };

export interface ChatProvider {
  readonly id: ProviderId;
  readonly displayName: string;
  getTitle(): string;
  getHeaderMount(): HeaderMount | null;
  getScrollContainers(): HTMLElement[];
  getPromptBoxStatus(isNetworkStreaming: boolean): PromptBoxStatus;
  isUiGenerating(): boolean;
  submitPrompt(
    text: string,
    isNetworkStreaming: () => boolean,
    onProgress: (msg: string) => void
  ): Promise<Except<string, null>>;
  parseRequestTurns(payload: unknown): ExtractedTurn[];
  parseStreamCandidates(rawResponse: string): Except<string, string[]>;
  generation: GenerationPolicy;
  extractDomTurns(): Except<string, ExtractedTurn[]>;
  preferenceVote: PreferenceVoteCapability;
  variantSelection: VariantSelectionCapability;
  buildExportJson(turns: ExtractedTurn[], model: string, requestPayload: unknown): unknown;
}
