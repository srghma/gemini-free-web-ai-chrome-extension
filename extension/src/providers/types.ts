import type { Except } from "@core/types";
import type { ExtractedTurn, PreferenceVoteData, PromptBoxStatus, ProviderId } from "../types";

export interface HeaderMount {
  readonly container: HTMLElement;
  readonly floating: boolean;
}

export type GenerationPolicy = {
  isCancelled(rawResponse: string): boolean;
  readonly transientRecovery:
    | { readonly kind: "unsupported" }
    | {
        readonly kind: "supported";
        isTransient(rawResponse: string): boolean;
        continue(rawResponse: string, onProgress: (msg: string) => void): Promise<boolean>;
      };
};

export type PreferenceVoteCapability =
  | { readonly kind: "unsupported" }
  | {
      readonly kind: "supported";
      detect(): PreferenceVoteData | null;
    };

export type VariantSelectionCapability =
  | { readonly kind: "unsupported" }
  | {
      readonly kind: "supported";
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
  readonly generation: GenerationPolicy;
  extractDomTurns(): Except<string, ExtractedTurn[]>;
  readonly preferenceVote: PreferenceVoteCapability;
  readonly variantSelection: VariantSelectionCapability;
  buildExportJson(turns: ExtractedTurn[], model: string, requestPayload: unknown): unknown;
}
