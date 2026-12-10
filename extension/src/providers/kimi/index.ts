import type { ExtractedTurn } from "../../types";
import { isVisible } from "../../utils/dom";
import { extractMarkdownFromDom } from "../shared/markdown";
import type { ChatProvider } from "../types";
import { extractKimiTextFromConnectStream, parseKimiRequestTurns } from "./networkParser";
import { getKimiPromptStatus, isKimiGenerating, submitKimiPrompt } from "./promptBox";

// Kimi assistant bubbles render as markdown; user bubbles are plain text.
const ASSISTANT_SELECTOR = ".markdown";
const MESSAGE_SELECTOR = '[class*="segment-content"], [class*="message-content"]';
const BLOCK_TAGS = new Set(["p", "li", "blockquote"]);

function isKimiBlock(el: HTMLElement, tag: string): boolean {
  if (BLOCK_TAGS.has(tag)) return true;
  if (/^h[1-6]$/.test(tag)) return true;
  return /markdown-paragraph|paragraph/i.test(el.className);
}

function extractKimiDomTurns(): ExtractedTurn[] {
  // Pick top-most message containers only: a nested `.markdown` inside a
  // segment/message element must not produce a duplicate turn.
  const containers = Array.from(
    document.querySelectorAll<HTMLElement>(`${MESSAGE_SELECTOR}, ${ASSISTANT_SELECTOR}`)
  ).filter((el) => {
    if (!isVisible(el)) return false;
    const parent = el.parentElement?.closest<HTMLElement>(
      `${MESSAGE_SELECTOR}, ${ASSISTANT_SELECTOR}`
    );
    return !parent;
  });

  const turns: ExtractedTurn[] = [];
  for (let i = 0; i < containers.length; i += 1) {
    const el = containers[i];
    if (!el) continue;
    const isAssistant =
      el.matches(ASSISTANT_SELECTOR) || el.querySelector(ASSISTANT_SELECTOR) !== null;
    const text = isAssistant
      ? extractMarkdownFromDom(el, { isBlockElement: isKimiBlock })
      : (el.textContent || "").trim();
    if (!text) continue;
    turns.push({
      id: `kimi_dom_${i}`,
      type: isAssistant ? "ai_chat" : "user",
      status: "completed",
      ...(isAssistant ? { chatContent: text } : { userContent: text }),
      codeBlocks: [],
    });
  }
  return turns;
}

export const kimiProvider: ChatProvider = {
  id: "kimi",
  displayName: "Kimi",

  getTitle() {
    return document.title.replace(/\s*-\s*Kimi$/i, "").trim() || "Kimi";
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
    return getKimiPromptStatus(isNetworkStreaming);
  },

  isUiGenerating() {
    return isKimiGenerating();
  },

  submitPrompt(text, isNetworkStreaming, onProgress) {
    return submitKimiPrompt(text, isNetworkStreaming, onProgress);
  },

  parseRequestTurns(payload) {
    return parseKimiRequestTurns(payload);
  },

  parseStreamCandidates(rawResponse) {
    const text = extractKimiTextFromConnectStream(rawResponse);
    return text.trim().length > 0 ? [text] : [];
  },

  extractDomTurns() {
    return extractKimiDomTurns();
  },
};
