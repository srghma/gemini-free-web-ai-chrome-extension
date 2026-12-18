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
  parseStreamCandidates(rawResponse: string): Except<string, string[]>;
  /** True when the provider ended this stream because the user stopped generation. */
  isGenerationCancelled?(rawResponse: string): boolean;
  /**
   * True when the stream ended with a recoverable server error (e.g. DeepSeek
   * "Servidor no disponible temporalmente") and the page shows a Continue
   * button. The provider's `maybeAutoContinue` will click it after the
   * configured delay.
   */
  isGenerationTransientError?(rawResponse: string): boolean;
  /**
   * When `isGenerationTransientError` is true, wait the configured delay and
   * click the Continue button so the page resumes. Returns true when a click
   * was performed (the resumed generation will emit its own
   * `bridge_generation_start`).
   */
  maybeAutoContinue?(rawResponse: string, onProgress: (msg: string) => void): Promise<boolean>;
  extractDomTurns(): Except<string, ExtractedTurn[]>;
  detectPreferenceVote?(): PreferenceVoteData | null;
  clickVariantChoice?(index: number): Promise<boolean>;
  buildExportJson?(turns: ExtractedTurn[], model: string, requestPayload: unknown): unknown;
}
