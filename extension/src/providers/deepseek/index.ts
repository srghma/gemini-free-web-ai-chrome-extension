import type { ExtractedTurn } from "../../types";
import { isVisible } from "../../utils/dom";
import type { ChatProvider } from "../types";
import { extractDeepSeekTextFromSse, parseDeepSeekRequestTurns } from "./networkParser";
import { getDeepSeekPromptStatus, isDeepSeekGenerating, submitDeepSeekPrompt } from "./promptBox";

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

function extractMarkdownFromElement(root: HTMLElement): string {
  const parts: string[] = [];

  const walk = (node: Node): void => {
    if (node.nodeType === Node.TEXT_NODE) {
      parts.push(node.textContent || "");
      return;
    }
    if (node.nodeType !== Node.ELEMENT_NODE) return;

    const el = node as HTMLElement;
    const tag = el.tagName.toLowerCase();

    if (tag === "button" || el.getAttribute("role") === "button") {
      return;
    }

    if (tag === "pre") {
      const codeEl = el.querySelector("code");
      const lang = detectCodeBlockLang(el, codeEl);
      const codeText = (codeEl?.textContent ?? el.textContent ?? "").replace(/\n+$/, "");
      parts.push(`\n\`\`\`${lang}\n${codeText}\n\`\`\`\n\n`);
      return;
    }

    if (
      el.classList.contains("md-code-block-banner") ||
      (typeof el.className === "string" && el.className.includes("code-block-banner"))
    ) {
      return;
    }

    const isBlock =
      tag === "p" ||
      tag === "li" ||
      tag === "blockquote" ||
      /^h[1-6]$/.test(tag) ||
      el.classList.contains("ds-markdown-paragraph");

    for (const child of Array.from(el.childNodes)) {
      walk(child);
    }

    if (isBlock) {
      parts.push("\n\n");
    } else if (tag === "br") {
      parts.push("\n");
    }
  };

  walk(root);
  return parts
    .join("")
    .replace(/\n{3,}/g, "\n\n")
    .trim();
}

function extractDeepSeekDomTurns(): ExtractedTurn[] {
  const msgNodes = Array.from(document.querySelectorAll<HTMLElement>(".ds-message"));
  const turns: ExtractedTurn[] = [];
  for (let i = 0; i < msgNodes.length; i += 1) {
    const node = msgNodes[i];
    if (!node) continue;
    const mdNode = node.querySelector<HTMLElement>(".ds-markdown");
    if (mdNode) {
      const text = extractMarkdownFromElement(mdNode);
      if (!text) continue;
      turns.push({
        id: `ds_dom_${i}`,
        type: "ai_chat",
        status: "completed",
        chatContent: text,
        codeBlocks: [],
      });
    } else {
      const text = (node.textContent || "").trim();
      if (!text) continue;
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
    const text = extractDeepSeekTextFromSse(rawResponse);
    return text.trim().length > 0 ? [text] : [];
  },

  extractDomTurns() {
    return extractDeepSeekDomTurns();
  },
};
