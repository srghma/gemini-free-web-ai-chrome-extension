import { type Except, Except_error, Except_ok } from "@core/types";
import type { ExtractedTurn } from "../../types";
import { isVisible } from "../../utils/dom";
import { buildDefaultExportJson } from "../shared/export";
import { extractMarkdownFromDom } from "../shared/markdown";
import type { ChatProvider } from "../types";
import { isQwenGenerationCancelled, parseQwenRequestTurns, parseQwenSse } from "./networkParser";
import { getQwenPromptStatus, isQwenGenerating, submitQwenPrompt } from "./promptBox";

// Best-effort DOM extraction for cold-load history only (live replies come from
// the SSE interception). Qwen renders assistant messages as markdown.
const ASSISTANT_SELECTOR = ".markdown";
// Qwen nests many unrelated elements with "message" in their class names,
// including the container for the entire conversation. Match actual turns only.
const MESSAGE_SELECTOR = ".qwen-chat-message";
const BLOCK_TAGS = new Set(["p", "li", "blockquote"]);

function isQwenBlock(el: HTMLElement, tag: string): boolean {
  if (BLOCK_TAGS.has(tag)) return true;
  if (/^h[1-6]$/.test(tag)) return true;
  return /paragraph/i.test(el.className);
}

function extractQwenDomTurns(): Except<string, ExtractedTurn[]> {
  const containers = Array.from(document.querySelectorAll<HTMLElement>(MESSAGE_SELECTOR)).filter(
    isVisible
  );
  if (containers.length === 0) {
    const conversation = document.querySelector<HTMLElement>(".chat-messages-container");
    if (conversation?.textContent.trim()) {
      return Except_error(
        "Qwen conversation text is visible, but no .qwen-chat-message turn wrappers were found"
      );
    }
    return Except_ok([]);
  }

  const turns: ExtractedTurn[] = [];
  for (let i = 0; i < containers.length; i += 1) {
    const el = containers[i];
    if (!el) continue;
    const isAssistant =
      el.classList.contains("qwen-chat-message-assistant") ||
      el.querySelector(ASSISTANT_SELECTOR) !== null;
    const isUser =
      el.classList.contains("qwen-chat-message-user") ||
      el.querySelector(".chat-user-message") !== null;
    if (isAssistant === isUser) {
      return Except_error(
        `Unrecognized Qwen message role on .qwen-chat-message: ${String(el.className).slice(0, 160)}`
      );
    }

    if (isAssistant) {
      // Remove thinking/tool status blocks before extraction (confirmed by DOM inspection)
      const extractionRoot = el.cloneNode(true) as HTMLElement;
      const thinkingBlocks = extractionRoot.querySelectorAll<HTMLElement>(
        ".qwen-chat-thinking-tool-status-card-wraper"
      );
      for (const block of thinkingBlocks) {
        block.remove();
      }

      for (const pre of Array.from(extractionRoot.querySelectorAll<HTMLElement>("pre"))) {
        if (!pre.querySelector("code") && pre.querySelectorAll(".view-line").length === 0) {
          return Except_error(
            `Qwen code block has neither <code> content nor Monaco .view-line nodes (message ${i})`
          );
        }
      }

      const text = extractMarkdownFromDom(extractionRoot, {
        isBlockElement: isQwenBlock,
        detectCodeLang: (preEl, codeEl) => {
          const codeClass = codeEl?.className || "";
          const language = codeClass.match(/language-([a-z0-9_+-]+)/i)?.[1];
          if (language) return language;
          return (
            preEl
              .querySelector<HTMLElement>(".qwen-markdown-code-header > div:first-child")
              ?.textContent?.trim() || ""
          );
        },
      }).trim();
      if (!text) {
        const content = extractionRoot.querySelector<HTMLElement>(".response-message-content");
        if (content?.textContent?.trim()) {
          return Except_error(
            `Qwen assistant message ${i} has content that DOM extraction could not read`
          );
        }
        continue;
      }
      turns.push({
        id: `qwen_dom_${i}`,
        type: "ai_chat",
        status: "completed",
        chatContent: text,
        codeBlocks: [],
      });
    } else if (isUser) {
      const text = (el.textContent || "").trim();
      if (!text) continue;

      // Skip pure attachment cards using structural DOM checks.
      // Attachment cards have an SVG icon, a focusable container (tabindex="0"),
      // and short text content. This is much more robust than regex-matching
      // file extensions and sizes, and won't break if the UI text changes.
      const isLikelyAttachment =
        el.querySelector("svg") !== null &&
        el.querySelector('[tabindex="0"]') !== null &&
        text.length < 200;

      if (isLikelyAttachment) {
        continue;
      }

      turns.push({
        id: `qwen_dom_${i}`,
        type: "user",
        status: "completed",
        userContent: text,
        codeBlocks: [],
      });
    }
  }
  return Except_ok(turns);
}

export const qwenProvider: ChatProvider = {
  id: "qwen",
  displayName: "Qwen",

  getTitle() {
    return document.title.replace(/\s*[-|]\s*Qwen.*$/i, "").trim() || "Qwen";
  },

  getHeaderMount() {
    const header =
      document.querySelector<HTMLElement>("header") ||
      document.querySelector<HTMLElement>('[class*="header" i]');
    if (header && isVisible(header)) {
      return { container: header, floating: false };
    }
    return document.body ? { container: document.body, floating: true } : null;
  },

  getScrollContainers() {
    return Array.from(
      document.querySelectorAll<HTMLElement>('[class*="scroll"], main, [class*="chat"]')
    ).filter((el) => el.scrollHeight > el.clientHeight);
  },

  getPromptBoxStatus(isNetworkStreaming) {
    return getQwenPromptStatus(isNetworkStreaming);
  },

  isUiGenerating() {
    return isQwenGenerating();
  },

  submitPrompt(text, isNetworkStreaming, onProgress) {
    return submitQwenPrompt(text, isNetworkStreaming, onProgress);
  },

  parseRequestTurns(payload) {
    return parseQwenRequestTurns(payload);
  },

  parseStreamCandidates(rawResponse) {
    const parsed = parseQwenSse(rawResponse);
    if (parsed.t !== "ok") {
      return Except_error(`[Qwen SSE Error] ${JSON.stringify(parsed.error)}`);
    }
    if (parsed.v.trim().length === 0) return Except_ok([]);
    return Except_ok([parsed.v]);
  },

  generation: {
    isCancelled: (rawResponse) => isQwenGenerationCancelled(rawResponse),
    transientRecovery: { kind: "unsupported" },
  },

  preferenceVote: { kind: "unsupported" },
  variantSelection: { kind: "unsupported" },

  extractDomTurns() {
    return extractQwenDomTurns();
  },

  buildExportJson(turns, model) {
    return buildDefaultExportJson(this.id, this.getTitle(), model, turns);
  },
};
