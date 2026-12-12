import type { ExtractedTurn } from "../../types";
import { isVisible } from "../../utils/dom";
import type { ChatProvider } from "../types";
import { parseChatGptRequestTurns, parseChatGptSse } from "./networkParser";
import { getChatGptPromptStatus, isChatGptGenerating, submitChatGptPrompt } from "./promptBox";

function extractChatGptDomTurns(): ExtractedTurn[] {
  const nodes = Array.from(document.querySelectorAll<HTMLElement>("[data-message-author-role]"));
  const turns: ExtractedTurn[] = [];
  for (let i = 0; i < nodes.length; i += 1) {
    const el = nodes[i];
    if (!el) continue;
    const role = el.getAttribute("data-message-author-role");
    const msgId = el.getAttribute("data-message-id") || `cgpt_dom_${i}`;
    const text = (el.textContent || "").trim();
    if (!text) continue;
    if (role === "user") {
      turns.push({
        id: msgId,
        type: "user",
        status: "completed",
        userContent: text,
        codeBlocks: [],
      });
    } else if (role === "assistant") {
      turns.push({
        id: msgId,
        type: "ai_chat",
        status: "completed",
        chatContent: text,
        codeBlocks: [],
      });
    }
  }
  return turns;
}

export const chatGptProvider: ChatProvider = {
  id: "chatgpt",
  displayName: "ChatGPT",

  getTitle() {
    return document.title.replace(/\s*-\s*ChatGPT$/i, "").trim() || "ChatGPT";
  },

  getHeaderMount() {
    const header =
      document.querySelector<HTMLElement>("header#page-header") ||
      document.querySelector<HTMLElement>("main header") ||
      document.querySelector<HTMLElement>('[data-testid="top-bar"]');
    if (header && isVisible(header)) {
      return { container: header, floating: false };
    }
    return document.body ? { container: document.body, floating: true } : null;
  },

  getScrollContainers() {
    const candidates = Array.from(
      document.querySelectorAll<HTMLElement>(
        'main [class*="overflow-y-auto"], [class*="react-scroll-to-bottom"] > div, main'
      )
    );
    return candidates.filter((el) => el.scrollHeight > el.clientHeight);
  },

  getPromptBoxStatus(isNetworkStreaming) {
    return getChatGptPromptStatus(isNetworkStreaming);
  },

  isUiGenerating() {
    return isChatGptGenerating();
  },

  submitPrompt(text, isNetworkStreaming, onProgress) {
    return submitChatGptPrompt(text, isNetworkStreaming, onProgress);
  },

  parseRequestTurns(payload) {
    return parseChatGptRequestTurns(payload);
  },

  parseStreamCandidates(rawResponse) {
    const parsed = parseChatGptSse(rawResponse);
    if (parsed.t !== "ok" || parsed.v.trim().length === 0) return [];
    return [parsed.v];
  },

  extractDomTurns() {
    return extractChatGptDomTurns();
  },
};
