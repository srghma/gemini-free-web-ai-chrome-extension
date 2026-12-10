export type ProviderId = "aistudio" | "chatgpt" | "deepseek" | "kimi" | "qwen";

export interface ExtractedCodeBlock {
  language: string;
  code: string;
}

export interface ExtractedTurn {
  id: string;
  type: "user" | "ai_thinking" | "ai_chat" | "ai_both";
  status: "streaming" | "completed";
  userContent?: string;
  thinkingContent?: string;
  chatContent?: string;
  codeBlocks: ExtractedCodeBlock[];
}

export interface PreferenceOption {
  index: number;
  side: "left" | "right";
  text: string;
}

export interface PreferenceVoteData {
  question: string;
  options: PreferenceOption[];
  hasSubmitButton: boolean;
  isSubmitDisabled: boolean;
}

export interface PromptBoxStatus {
  hasText: boolean;
  charCount: number;
  promptText: string;
  buttonLabel: string;
  isButtonDisabled: boolean;
  isAiPrinting: boolean;
}

export type BridgeConnectionStatus = "ready" | "running" | "waiting" | "error" | "offline";

export interface BridgeGenerationStartDetail {
  provider: ProviderId;
  model?: string;
  payload?: unknown;
}

export interface BridgeGenerationChunkDetail {
  provider: ProviderId;
  model?: string;
  rawResponse: string;
  requestPayload?: unknown;
}

export interface BridgeGenerationEndDetail {
  provider: ProviderId;
  model?: string;
  fullResponse: string;
  requestPayload?: unknown;
}
