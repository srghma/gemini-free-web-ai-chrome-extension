import { Except_error, Except_ok } from "@core/types";
import type { ExtractedTurn } from "../../types";
import { isVisible } from "../../utils/dom";
import { buildDefaultExportJson } from "../shared/export";
import { extractMarkdownFromDom } from "../shared/markdown";
import type { ChatProvider } from "../types";
import {
  formatChatGptParseError,
  parseChatGptRequestTurns,
  parseChatGptSse,
} from "./networkParser";
import { getChatGptPromptStatus, isChatGptGenerating, submitChatGptPrompt } from "./promptBox";

function extractChatGptDomTurns(): ExtractedTurn[] {
  const legacyNodes = Array.from(
    document.querySelectorAll<HTMLElement>("[data-message-author-role]")
  );
  if (legacyNodes.length > 0) {
    const turns: ExtractedTurn[] = [];
    for (let i = 0; i < legacyNodes.length; i += 1) {
      const el = legacyNodes[i];
      if (!el) continue;
      const role = el.getAttribute("data-message-author-role");
      const msgId = el.getAttribute("data-message-id") || `cgpt_dom_${i}`;
      const text =
        role === "assistant"
          ? extractMarkdownFromDom(el, {
              shouldSkipElement: (child) =>
                child.hasAttribute("data-conversation-role") ||
                child.classList.contains("sr-only") ||
                child.getAttribute("data-markdown-copy") === "exclude",
            }).trim()
          : (el.textContent || "").trim();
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

  const nodes = Array.from(
    document.querySelectorAll<HTMLElement>(
      '[data-user-message-bubble="true"], [data-chatgpt-assistant-response]'
    )
  );
  const turns: ExtractedTurn[] = [];
  for (let i = 0; i < nodes.length; i += 1) {
    const el = nodes[i];
    if (!el) continue;

    if (el.matches('[data-user-message-bubble="true"]')) {
      const text = (el.textContent || "").trim();
      if (!text) continue;
      const msgId =
        el.closest("[data-transcript-key]")?.getAttribute("data-transcript-key") ||
        `cgpt_dom_user_${i}`;
      turns.push({
        id: msgId,
        type: "user",
        status: "completed",
        userContent: text,
        codeBlocks: [],
      });
    } else if (el.matches("[data-chatgpt-assistant-response]")) {
      const target =
        el.querySelector<HTMLElement>("[data-dil-response], [data-dil-source-message-id]") ?? el;
      // ChatGPT marks the message's copyable representation explicitly. Read
      // those content roots to preserve the same Markdown/code text as Copy,
      // without clicking the UI or scraping its toolbar labels.
      const copyRoots = [
        ...(target.matches('[data-markdown-copy="contents"]') ? [target] : []),
        ...Array.from(target.querySelectorAll<HTMLElement>('[data-markdown-copy="contents"]')),
      ].filter((root) => !root.parentElement?.closest('[data-markdown-copy="contents"]'));
      const extractFrom = (roots: HTMLElement[]): string =>
        roots
          .map((root) =>
            extractMarkdownFromDom(root, {
              shouldSkipElement: (child) =>
                child.hasAttribute("data-conversation-role") ||
                child.classList.contains("sr-only") ||
                child.getAttribute("data-markdown-copy") === "exclude",
            }).trim()
          )
          .filter(Boolean)
          .join("\n\n");
      // Some ChatGPT responses mark empty/partial copy containers. Prefer the
      // copy representation when it has text, otherwise extract the full
      // response target so an assistant turn is not silently discarded.
      const text = extractFrom(copyRoots) || extractFrom([target]);
      if (!text) continue;
      const msgId =
        target.getAttribute("data-dil-source-message-id") ||
        target.getAttribute("data-dil-message-id") ||
        el.getAttribute("data-chatgpt-search-message-ids") ||
        `cgpt_dom_ai_${i}`;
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
    const rightSlot =
      document.querySelector<HTMLElement>('[data-app-shell-main-titlebar="true"] > .ms-auto') ||
      document.querySelector<HTMLElement>('[data-app-shell-header-toolbar="true"] > .ms-auto') ||
      document.querySelector<HTMLElement>("header#page-header") ||
      document.querySelector<HTMLElement>('[data-testid="top-bar"]');
    if (rightSlot && isVisible(rightSlot)) {
      return { container: rightSlot, floating: false };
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
    if (parsed.t !== "ok") {
      return Except_error(`[ChatGPT SSE Error] ${formatChatGptParseError(parsed.error)}`);
    }
    if (parsed.v.trim().length === 0) return Except_ok([]);
    return Except_ok([parsed.v]);
  },

  generation: {
    isCancelled: () => false,
    transientRecovery: { kind: "unsupported" },
  },

  preferenceVote: { kind: "unsupported" },
  variantSelection: { kind: "unsupported" },

  extractDomTurns() {
    return Except_ok(extractChatGptDomTurns());
  },

  buildExportJson(turns, model) {
    return buildDefaultExportJson(this.id, this.getTitle(), model, turns);
  },
};
