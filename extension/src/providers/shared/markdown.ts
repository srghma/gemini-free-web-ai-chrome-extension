// Shared DOM -> Markdown extractor used by web-chat providers whose assistant
// messages render as HTML. Provider-specific quirks are injected via options so
// the walk logic stays in one place.

export interface MarkdownExtractOptions {
  /** Resolve the fence language for a <pre> block. */
  detectCodeLang?: (preEl: HTMLElement, codeEl: HTMLElement | null) => string;
  /** Treat an element as a block (adds a paragraph break after it). */
  isBlockElement?: (el: HTMLElement, tag: string) => boolean;
  /** Skip an element entirely (e.g. code-block banners / toolbars). */
  shouldSkipElement?: (el: HTMLElement, tag: string) => boolean;
}

const HEADING_RE = /^h[1-6]$/;

const defaultDetectLang = (_pre: HTMLElement, codeEl: HTMLElement | null): string => {
  const cls = codeEl?.className || "";
  const m = cls.match(/language-([a-z0-9_+-]+)/i);
  return m?.[1] || "";
};

const defaultIsBlock = (_el: HTMLElement, tag: string): boolean =>
  tag === "p" || tag === "li" || tag === "blockquote" || HEADING_RE.test(tag);

export function extractMarkdownFromDom(
  root: HTMLElement,
  options: MarkdownExtractOptions = {}
): string {
  const detectLang = options.detectCodeLang ?? defaultDetectLang;
  const isBlockEl = options.isBlockElement ?? defaultIsBlock;
  const skipEl = options.shouldSkipElement;
  const parts: string[] = [];

  const walk = (node: Node): void => {
    if (node.nodeType === Node.TEXT_NODE) {
      parts.push(node.textContent || "");
      return;
    }
    if (node.nodeType !== Node.ELEMENT_NODE) return;

    const el = node as HTMLElement;
    const tag = el.tagName.toLowerCase();

    if (tag === "button" || el.getAttribute("role") === "button") return;
    if (skipEl?.(el, tag)) return;

    if (tag === "pre") {
      const codeEl = el.querySelector("code");
      const lang = detectLang(el, codeEl);
      // Monaco-based renderers (including Qwen) expose code as one .view-line
      // element per visible line, with no <code> element. Avoid textContent on
      // the whole <pre>: it also includes toolbar labels and line numbers.
      const monacoLines = Array.from(el.querySelectorAll<HTMLElement>(".view-line"));
      const monacoText = monacoLines.length
        ? monacoLines.map((line) => (line.textContent || "").replace(/\u00a0/g, " ")).join("\n")
        : null;
      const codeElementText = codeEl?.textContent;
      const codeText = (
        codeElementText?.trim()
          ? codeElementText
          : (monacoText ?? codeElementText ?? el.textContent ?? "")
      ).replace(/\n+$/, "");
      parts.push(`\n\`\`\`${lang}\n${codeText}\n\`\`\`\n\n`);
      return;
    }

    for (const child of Array.from(el.childNodes)) walk(child);

    if (isBlockEl(el, tag)) parts.push("\n\n");
    else if (tag === "br") parts.push("\n");
  };

  walk(root);
  return parts
    .join("")
    .replace(/\n{3,}/g, "\n\n")
    .trim();
}
