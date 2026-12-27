import { Except_error, Except_ok } from "@core/types";
import { CONFIG } from "../../config";
import { hashText, recordDiagnostic } from "../../diagnostics";
import type { ExtractedTurn } from "../../types";
import { isVisible, sleep } from "../../utils/dom";
import { domMessageKey, stableDomMessageId } from "../shared/domIdentity";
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

const MAX_DOM_DIAGNOSTIC_NODES = 50;
// Enable with localStorage.setItem("gemini_bridge_debug_deepseek_dom", "true") and reload.
const DEEPSEEK_DOM_DEBUG_KEY = "gemini_bridge_debug_deepseek_dom";
let previousDeepSeekMessageNodes: HTMLElement[] = [];
let deepSeekMutationObserver: MutationObserver | null = null;

const isDeepSeekDomDebugEnabled = (): boolean => {
  try {
    return localStorage.getItem(DEEPSEEK_DOM_DEBUG_KEY) === "true";
  } catch {
    return false;
  }
};

const deepSeekMessageKey = domMessageKey;

const summarizeDeepSeekMessageNode = (node: HTMLElement, index: number) => {
  const text = node.textContent ?? "";
  return {
    index,
    key: deepSeekMessageKey(node),
    textLength: text.length,
    textHash: hashText(text),
    connected: node.isConnected,
  };
};

const recordDeepSeekDomSnapshot = (nodes: HTMLElement[]): void => {
  if (!isDeepSeekDomDebugEnabled()) return;
  const previous = previousDeepSeekMessageNodes;
  const previousSet = new Set(previous);
  const removed = previous.filter((node) => !node.isConnected);
  const added = nodes.filter((node) => !previousSet.has(node));
  recordDiagnostic("deepseek_dom_snapshot", {
    provider: "deepseek",
    href: typeof location === "undefined" ? "" : location.href,
    previousNodeCount: previous.length,
    nodeCount: nodes.length,
    removedNodeCount: removed.length,
    addedNodeCount: added.length,
    nodes: nodes.slice(0, MAX_DOM_DIAGNOSTIC_NODES).map(summarizeDeepSeekMessageNode),
    removedNodes: removed
      .slice(0, MAX_DOM_DIAGNOSTIC_NODES)
      .map((node) => summarizeDeepSeekMessageNode(node, previous.indexOf(node))),
    truncated: nodes.length > MAX_DOM_DIAGNOSTIC_NODES || removed.length > MAX_DOM_DIAGNOSTIC_NODES,
  });
  previousDeepSeekMessageNodes = nodes;
};

const deepSeekMessageNodesIn = (node: Node): HTMLElement[] => {
  if (!(node instanceof HTMLElement)) return [];
  return [
    ...(node.matches(".ds-message") ? [node] : []),
    ...Array.from(node.querySelectorAll<HTMLElement>(".ds-message")),
  ];
};

const recordDeepSeekDomMutations = (mutations: MutationRecord[]): void => {
  if (!isDeepSeekDomDebugEnabled()) return;
  const removed = new Set<HTMLElement>();
  const added = new Set<HTMLElement>();
  for (const mutation of mutations) {
    for (const node of Array.from(mutation.removedNodes)) {
      for (const message of deepSeekMessageNodesIn(node)) removed.add(message);
    }
    for (const node of Array.from(mutation.addedNodes)) {
      for (const message of deepSeekMessageNodesIn(node)) added.add(message);
    }
  }
  if (removed.size === 0 && added.size === 0) return;
  recordDiagnostic("deepseek_dom_mutation", {
    provider: "deepseek",
    href: typeof location === "undefined" ? "" : location.href,
    removedNodeCount: removed.size,
    addedNodeCount: added.size,
    removedNodes: Array.from(removed)
      .slice(0, MAX_DOM_DIAGNOSTIC_NODES)
      .map((node) => summarizeDeepSeekMessageNode(node, -1)),
    addedNodes: Array.from(added)
      .slice(0, MAX_DOM_DIAGNOSTIC_NODES)
      .map((node) => summarizeDeepSeekMessageNode(node, -1)),
  });
};

const ensureDeepSeekDomMutationObserver = (): void => {
  if (
    !isDeepSeekDomDebugEnabled() ||
    deepSeekMutationObserver !== null ||
    typeof MutationObserver === "undefined" ||
    typeof document === "undefined" ||
    !document.body
  ) {
    return;
  }
  deepSeekMutationObserver = new MutationObserver(recordDeepSeekDomMutations);
  deepSeekMutationObserver.observe(document.body, { childList: true, subtree: true });
};

function extractDeepSeekDomTurns(): ExtractedTurn[] {
  const msgNodes = Array.from(document.querySelectorAll<HTMLElement>(".ds-message"));
  ensureDeepSeekDomMutationObserver();
  recordDeepSeekDomSnapshot(msgNodes);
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
        id: stableDomMessageId(node, "ds_dom"),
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
        id: stableDomMessageId(node, "ds_dom"),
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
