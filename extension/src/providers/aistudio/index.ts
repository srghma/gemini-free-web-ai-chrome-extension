import type { ChatProvider } from "../types";
import { buildExportJson } from "./jsonExporter";
import { extractCandidatesFromClosureResponse, parseTurnsFromRequest } from "./networkParser";
import { getPromptBoxStatus, isRunButtonLoading, submitPrompt } from "./promptBox";
import { clickVariantChoice, detectPreferenceVote } from "./variantDetector";

export const aiStudioProvider: ChatProvider = {
  id: "aistudio",
  displayName: "Google AI Studio",

  getTitle() {
    return document.title.replace(" - Google AI Studio", "").trim() || "AI Studio";
  },

  getHeaderMount() {
    const container =
      document.querySelector<HTMLElement>("ms-header .toolbar-right") ||
      document.querySelector<HTMLElement>("ms-header") ||
      document.querySelector<HTMLElement>("ms-playground-toolbar");
    return container ? { container, floating: false } : null;
  },

  getScrollContainers() {
    return [
      document.querySelector<HTMLElement>("ms-autoscroll-container"),
      document.querySelector<HTMLElement>(".chat-view-container"),
      document.querySelector<HTMLElement>(".chat-container"),
    ].filter((el): el is HTMLElement => el !== null);
  },

  getPromptBoxStatus(isNetworkStreaming) {
    return getPromptBoxStatus(isNetworkStreaming);
  },

  isUiGenerating() {
    return isRunButtonLoading();
  },

  submitPrompt(text, isNetworkStreaming, onProgress) {
    return submitPrompt(text, isNetworkStreaming, onProgress);
  },

  parseRequestTurns(payload) {
    return parseTurnsFromRequest(payload);
  },

  parseStreamCandidates(rawResponse) {
    return extractCandidatesFromClosureResponse(rawResponse);
  },

  detectPreferenceVote() {
    return detectPreferenceVote();
  },

  clickVariantChoice(index) {
    return clickVariantChoice(index);
  },

  buildExportJson(turns, model, requestPayload) {
    return buildExportJson(turns, model, requestPayload);
  },
};
