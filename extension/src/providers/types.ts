import type { Except } from "@core/types";
import type { ExtractedTurn, PreferenceVoteData, PromptBoxStatus, ProviderId } from "../types";

export interface HeaderMount {
  container: HTMLElement;
  floating: boolean;
}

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
  parseStreamCandidates(rawResponse: string): string[];
  /** True when the provider ended this stream because the user stopped generation. */
  isGenerationCancelled?(rawResponse: string): boolean;
  extractDomTurns(): Except<string, ExtractedTurn[]>;
  detectPreferenceVote?(): PreferenceVoteData | null;
  clickVariantChoice?(index: number): Promise<boolean>;
  buildExportJson?(turns: ExtractedTurn[], model: string, requestPayload: unknown): unknown;
}
