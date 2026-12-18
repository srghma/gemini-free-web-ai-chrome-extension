import { Except_error, Except_ok } from "@core/types";
import { CONFIG } from "../../config";
import type { ExtractedTurn } from "../../types";
import { isVisible, sleep } from "../../utils/dom";
import { buildDefaultExportJson } from "../shared/export";
import { extractMarkdownFromDom } from "../shared/markdown";
import type { ChatProvider } from "../types";
import {
  isDeepSeekTransientError,
  parseDeepSeekRequestTurns,
  parseDeepSeekSse,
} from "./networkParser";
import {
  findDeepSeekContinueButton,
  getDeepSeekPromptStatus,
  isDeepSeekGenerating,
  submitDeepSeekPrompt,
} from "./promptBox";

const KNOWN_FENCE_LANG_RE = /^[a-z0-9_+-]+$/i;
export function cleanBannerLangToken(raw: string): string {
  const words = raw.trim().split(/\s+/);
  for (const word of words) {
    const clean = word.replace(/(?:copy|copiar|download|descargar)+$/i, "").trim();
    if (
      clean &&
      KNOWN_FENCE_LANG_RE.test(clean) &&
      !/^(?:copy|copiar|download|descargar|code|text|plain|plaintext)$/i.test(clean)
    ) {
      return clean.toLowerCase();
    }
  }
  return "";
}

function extractBannerLangToken(banner: Element): string {
  const textTokens: string[] = [];
  const walkBanner = (node: Node): void => {
    if (node.nodeType === Node.TEXT_NODE) {
      const t = (node.textContent || "").trim();
      if (t) textTokens.push(t);
      return;
    }
    if (node.nodeType !== Node.ELEMENT_NODE) return;
    const el = node as HTMLElement;
    const tag = el.tagName.toLowerCase();
    if (
      tag === "button" ||
      tag === "svg" ||
      el.getAttribute("role") === "button" ||
      (typeof el.className === "string" && /\b(?:ds-icon-button|ds-button)\b/i.test(el.className))
    ) {
      return;
    }
    for (const child of Array.from(el.childNodes)) {
      walkBanner(child);
    }
  };
  walkBanner(banner);

  for (const token of textTokens) {
    const cleaned = cleanBannerLangToken(token);
    if (cleaned) return cleaned;
  }
  return "";
}

function detectCodeBlockLang(preEl: HTMLElement, codeEl: HTMLElement | null): string {
  const codeClass = codeEl?.className || "";
  const langMatch = codeClass.match(/language-([a-z0-9_+-]+)/i);
  if (langMatch?.[1]) return langMatch[1];

  const banner =
    preEl.previousElementSibling ||
    preEl.parentElement?.querySelector<HTMLElement>(
      "[class*='code-block-banner'], [class*='banner']"
    );
  if (banner) {
    return extractBannerLangToken(banner);
  }
  return "";
}

function isDeepSeekBlock(el: HTMLElement, tag: string): boolean {
  if (tag === "p" || tag === "li" || tag === "blockquote" || /^h[1-6]$/.test(tag)) return true;
  return el.classList.contains("ds-markdown-paragraph");
}

function isDeepSeekBanner(el: HTMLElement): boolean {
  if (el.classList.contains("md-code-block-banner")) return true;
  return typeof el.className === "string" && el.className.includes("code-block-banner");
}

function extractMarkdownFromElement(root: HTMLElement): string {
  return extractMarkdownFromDom(root, {
    detectCodeLang: (preEl, codeEl) => detectCodeBlockLang(preEl, codeEl),
    isBlockElement: isDeepSeekBlock,
    shouldSkipElement: (el) => isDeepSeekBanner(el),
  });
}

function extractDeepSeekDomTurns(): ExtractedTurn[] {
  const msgNodes = Array.from(document.querySelectorAll<HTMLElement>(".ds-message"));
  const turns: ExtractedTurn[] = [];
  for (let i = 0; i < msgNodes.length; i += 1) {
    const node = msgNodes[i];
    if (!node) continue;

    // DeepSeek can render reasoning and the final answer in sibling markdown
    // roots. Prefer the final-answer container when it is present.
    const mdNode =
      node.querySelector<HTMLElement>(".ds-assistant-message-main-content") ||
      node.querySelector<HTMLElement>(".ds-markdown");
    if (mdNode) {
      // The thinking indicator (e.g., class "_74c0879") is a sibling of .ds-markdown,
      // not a child. extractMarkdownFromElement naturally ignores it, so no regex is needed.
      const extractedText = extractMarkdownFromElement(mdNode).trim();
      if (!extractedText) continue;

      turns.push({
        id: `ds_dom_${i}`,
        type: "ai_chat",
        status: "completed",
        chatContent: extractedText,
        codeBlocks: [],
      });
    } else {
      const text = (node.textContent || "").trim();
      if (!text) continue;

      // Skip pure attachment cards using structural DOM checks.
      // Attachment cards have an SVG icon, a focusable container (tabindex="0"),
      // and short text content. This is much more robust than regex-matching
      // file extensions and sizes, and won't break if the UI text changes.
      const isLikelyAttachment =
        node.querySelector("svg") !== null &&
        node.querySelector('[tabindex="0"]') !== null &&
        text.length < 200;

      if (isLikelyAttachment) {
        continue;
      }

      turns.push({
        id: `ds_dom_${i}`,
        type: "user",
        status: "completed",
        userContent: text,
        codeBlocks: [],
      });
    }
  }
  return turns;
}

export const deepSeekProvider: ChatProvider = {
  id: "deepseek",
  displayName: "DeepSeek",

  getTitle() {
    return document.title.replace(/\s*-\s*DeepSeek$/i, "").trim() || "DeepSeek";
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
    const candidates = Array.from(
      document.querySelectorAll<HTMLElement>('[class*="ds-scroll-area"], main, [class*="scroll"]')
    );
    return candidates.filter((el) => el.scrollHeight > el.clientHeight);
  },

  getPromptBoxStatus(isNetworkStreaming) {
    return getDeepSeekPromptStatus(isNetworkStreaming);
  },

  isUiGenerating() {
    return isDeepSeekGenerating();
  },

  submitPrompt(text, isNetworkStreaming, onProgress) {
    return submitDeepSeekPrompt(text, isNetworkStreaming, onProgress);
  },

  parseRequestTurns(payload) {
    return parseDeepSeekRequestTurns(payload);
  },

  parseStreamCandidates(rawResponse) {
    const parsed = parseDeepSeekSse(rawResponse);
    if (parsed.t !== "ok") {
      return Except_error(`[DeepSeek SSE Error] ${JSON.stringify(parsed.error)}`);
    }
    if (parsed.v.trim().length === 0) return Except_ok([]);
    return Except_ok([parsed.v]);
  },

  extractDomTurns() {
    return Except_ok(extractDeepSeekDomTurns());
  },

  generation: {
    isCancelled: () => false,
    transientRecovery: {
      kind: "supported",
      isTransient: (rawResponse) => isDeepSeekTransientError(rawResponse),
      continue: async (_rawResponse, onProgress) => {
        const delayMs = CONFIG.deepseekContinueDelayMs;
        const clickAt = Date.now() + delayMs;
        const deadline = clickAt + 5000;
        let btn: HTMLElement | null = null;
        while (Date.now() < deadline) {
          btn = findDeepSeekContinueButton();
          if (btn && Date.now() >= clickAt) break;
          await sleep(150);
        }
        if (!btn) return false;
        onProgress(`DeepSeek server error; clicking Continue in ${Math.ceil(delayMs / 1000)}s...`);
        const stillThere = findDeepSeekContinueButton();
        if (!stillThere) return false;
        stillThere.click();
        return true;
      },
    },
  },

  preferenceVote: { kind: "unsupported" },
  variantSelection: { kind: "unsupported" },

  buildExportJson(turns, model) {
    return buildDefaultExportJson(this.id, this.getTitle(), model, turns);
  },
};
