import type { ExtractedTurn } from "../../types";
import { isVisible } from "../../utils/dom";
import { extractMarkdownFromDom } from "../shared/markdown";
import type { ChatProvider } from "../types";
import { parseQwenRequestTurns, parseQwenSse } from "./networkParser";
import { getQwenPromptStatus, isQwenGenerating, submitQwenPrompt } from "./promptBox";

// Best-effort DOM extraction for cold-load history only (live replies come from
// the SSE interception). Qwen renders assistant messages as markdown.
const ASSISTANT_SELECTOR = ".markdown";
const MESSAGE_SELECTOR = '[class*="message"], [class*="chat-item"]';
const BLOCK_TAGS = new Set(["p", "li", "blockquote"]);

function isQwenBlock(el: HTMLElement, tag: string): boolean {
  if (BLOCK_TAGS.has(tag)) return true;
  if (/^h[1-6]$/.test(tag)) return true;
  return /paragraph/i.test(el.className);
}

function extractQwenDomTurns(): ExtractedTurn[] {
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
      ? extractMarkdownFromDom(el, { isBlockElement: isQwenBlock })
      : (el.textContent || "").trim();
    if (!text) continue;
    turns.push({
      id: `qwen_dom_${i}`,
      type: isAssistant ? "ai_chat" : "user",
      status: "completed",
      ...(isAssistant ? { chatContent: text } : { userContent: text }),
      codeBlocks: [],
    });
  }
  return turns;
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
      throw new Error(`[Qwen SSE Error] ${JSON.stringify(parsed.error)}`);
    }
    if (parsed.v.trim().length === 0) return [];
    return [parsed.v];
  },

  extractDomTurns() {
    return extractQwenDomTurns();
  },
};
