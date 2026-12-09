import hljs from "highlight.js";

export function highlightHaskell(node: HTMLElement, code: string) {
  const apply = (src: string): void => {
    node.textContent = src;
    delete node.dataset.highlighted;
    node.className = "hljs language-haskell !bg-transparent !p-0";
    if (src.trim().length > 0 && hljs.getLanguage("haskell")) {
      hljs.highlightElement(node);
    }
  };
  apply(code);
  return {
    update(nextCode: string) {
      apply(nextCode);
    },
  };
}
