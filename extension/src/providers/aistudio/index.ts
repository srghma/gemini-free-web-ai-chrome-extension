import { Except_ok } from "@core/types";
import type { ExtractedTurn } from "../../types";
import { extractMarkdownFromDom } from "../shared/markdown";
import type { ChatProvider } from "../types";
import { buildExportJson } from "./jsonExporter";
import { extractCandidatesFromClosureResponse, parseTurnsFromRequest } from "./networkParser";
import { getPromptBoxStatus, isRunButtonLoading, submitPrompt } from "./promptBox";
import { clickVariantChoice, detectPreferenceVote } from "./variantDetector";

/**
 * Extracts conversation history from the DOM for cold-load hydration.
 * Targets AI Studio's specific web component structure (ms-chat-turn).
 */
function extractAiStudioDomTurns(): ExtractedTurn[] {
  const turns: ExtractedTurn[] = [];
  const chatTurns = Array.from(document.querySelectorAll<HTMLElement>("ms-chat-turn"));

  for (let i = 0; i < chatTurns.length; i += 1) {
    const turn = chatTurns[i];
    if (!turn) continue;

    const isUser = turn.classList.contains("user-turn");
    const isModel = turn.classList.contains("agent-turn") || turn.classList.contains("model-turn");
    const isThoughtActivity = turn.classList.contains("thought-activity-host");
    if (isThoughtActivity) continue;
    if (!isUser && !isModel) continue;

    // Extract text content from the turn's content area
    const contentEl =
      turn.querySelector<HTMLElement>(".turn-content") ||
      turn.querySelector<HTMLElement>("[class*='content']") ||
      turn;

    const text = isModel
      ? extractMarkdownFromDom(contentEl, {
          detectCodeLang: (preEl, codeEl) => {
            const language = preEl.closest("ms-code-block")?.getAttribute("data-test-language");
            if (language) return language;
            const className = codeEl?.className || "";
            return className.match(/language-([a-z0-9_+-]+)/i)?.[1] || "";
          },
          // AI Studio's code toolbar has visible labels ("code", language,
          // download) outside its buttons. They are UI chrome, not answer text.
          shouldSkipElement: (el) =>
            el.tagName.toLowerCase() === "mat-expansion-panel-header" ||
            el.classList.contains("turn-information"),
        })
      : (contentEl.textContent || "").trim();
    if (!text) continue;

    if (isUser) {
      turns.push({
        id: `as_dom_user_${i}`,
        type: "user",
        status: "completed",
        userContent: text,
        codeBlocks: [],
      });
    } else if (isModel) {
      turns.push({
        id: `as_dom_ai_${i}`,
        type: "ai_chat",
        status: "completed",
        chatContent: text,
        codeBlocks: [],
      });
    }
  }

  return turns;
}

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
    return Except_ok(extractCandidatesFromClosureResponse(rawResponse));
  },

  generation: {
    isCancelled: () => false,
    transientRecovery: { kind: "unsupported" },
  },

  preferenceVote: {
    kind: "supported",
    detect: () => detectPreferenceVote(),
  },

  variantSelection: {
    kind: "supported",
    click: (index) => clickVariantChoice(index),
  },

  buildExportJson(turns, model, requestPayload) {
    return buildExportJson(turns, model, requestPayload);
  },

  extractDomTurns() {
    return Except_ok(extractAiStudioDomTurns());
  },
};
