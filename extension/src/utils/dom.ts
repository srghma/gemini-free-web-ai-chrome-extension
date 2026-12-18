import { type Except, Except_error, Except_ok } from "@core/types";

export const sleep = (ms: number): Promise<void> =>
  new Promise((resolve) => setTimeout(resolve, ms));

export const isVisible = (el: Element | null | undefined): el is HTMLElement => {
  if (!(el instanceof HTMLElement)) return false;
  const style = getComputedStyle(el);
  if (style.display === "none" || style.visibility === "hidden") return false;
  const rect = el.getBoundingClientRect();
  return rect.width > 0 || rect.height > 0;
};

export const waitFor = async <T>(
  predicate: () => T | null | undefined,
  timeout = 7000,
  step = 40,
  onWaiting: (elapsedMs: number) => void
): Promise<T | null> => {
  const start = Date.now();
  let lastNotice = start;
  while (Date.now() - start < timeout) {
    const result = predicate();
    if (result) return result;
    const now = Date.now();
    if (now - lastNotice >= 1000) {
      lastNotice = now;
      onWaiting(now - start);
    }
    await sleep(step);
  }
  return null;
};

export const readComposerText = (el: HTMLElement | null): string => {
  if (!el) return "";
  if (el instanceof HTMLInputElement || el instanceof HTMLTextAreaElement) {
    return el.value;
  }
  return (el.textContent || "").replace(/\u00a0/g, " ");
};

export const dispatchPasteEvent = (el: HTMLElement, val: string): boolean => {
  if (typeof DataTransfer === "undefined" || typeof ClipboardEvent === "undefined") {
    return false;
  }
  const dt = new DataTransfer();
  dt.setData("text/plain", val);
  const ev = new ClipboardEvent("paste", {
    bubbles: true,
    cancelable: true,
    clipboardData: dt,
  });
  // dispatchEvent returns false when the target's paste handler calls preventDefault()
  return !el.dispatchEvent(ev);
};

export const setFormControlValue = (el: HTMLElement, val: string): void => {
  el.focus();

  if (el instanceof HTMLInputElement || el instanceof HTMLTextAreaElement) {
    el.select?.();
    if (dispatchPasteEvent(el, val)) {
      el.dispatchEvent(new Event("change", { bubbles: true }));
      return;
    }
    const proto =
      el instanceof HTMLTextAreaElement
        ? HTMLTextAreaElement.prototype
        : HTMLInputElement.prototype;
    const setter = Object.getOwnPropertyDescriptor(proto, "value")?.set;
    if (setter) {
      setter.call(el, val);
    } else {
      el.value = val;
    }

    el.dispatchEvent(new Event("focus", { bubbles: true }));
    el.dispatchEvent(
      new InputEvent("beforeinput", {
        bubbles: true,
        inputType: "insertText",
        data: val,
      })
    );
    el.dispatchEvent(
      new InputEvent("input", {
        bubbles: true,
        inputType: "insertText",
        data: val,
      })
    );
    el.dispatchEvent(new Event("change", { bubbles: true }));
    return;
  }

  // ContentEditable / ProseMirror editors (e.g. ChatGPT)
  const selection = window.getSelection();
  if (selection) {
    const range = document.createRange();
    range.selectNodeContents(el);
    selection.removeAllRanges();
    selection.addRange(range);
  }

  if (dispatchPasteEvent(el, val)) {
    el.dispatchEvent(new Event("change", { bubbles: true }));
    return;
  }

  let inserted = false;
  try {
    inserted = document.execCommand("insertText", false, val);
  } catch {
    inserted = false;
  }

  if (!inserted || readComposerText(el).trim() !== val.trim()) {
    el.textContent = val;
    el.dispatchEvent(
      new InputEvent("beforeinput", {
        bubbles: true,
        inputType: "insertText",
        data: val,
      })
    );
    el.dispatchEvent(
      new InputEvent("input", {
        bubbles: true,
        inputType: "insertText",
        data: val,
      })
    );
  }
  el.dispatchEvent(new Event("change", { bubbles: true }));
};

export interface WaitReadyOptions {
  minQuietMs: number;
  maxWaitMs?: number;
  observeTarget: HTMLElement;
  isNetworkStreaming: () => boolean;
  isUiGenerating: () => boolean;
  isInputEmpty: () => boolean;
  onProgress: (msg: string) => void;
  onBeforeCheck?: () => void;
}

export const waitForReadyToSubmit = (opts: WaitReadyOptions): Promise<Except<string, null>> =>
  new Promise((resolve) => {
    const maxWaitMs = opts.maxWaitMs ?? 30000;
    opts.onBeforeCheck?.();
    let lastMutation = Date.now();
    const start = Date.now();

    const observer = new MutationObserver((mutations) => {
      const isExternal = mutations.some((m) => {
        const target = m.target as HTMLElement | null;
        return !(target?.closest ? target : target?.parentElement)?.closest(
          "#gemini-bridge-status"
        );
      });
      if (isExternal) {
        lastMutation = Date.now();
      }
    });

    observer.observe(opts.observeTarget, {
      childList: true,
      subtree: true,
      characterData: true,
      attributes: true,
      attributeFilter: ["class", "disabled", "aria-disabled"],
    });

    const interval = setInterval(() => {
      opts.onBeforeCheck?.();
      const now = Date.now();
      const streaming = opts.isNetworkStreaming();
      const uiBusy = opts.isUiGenerating();
      const empty = opts.isInputEmpty();
      const quiet = now - lastMutation >= opts.minQuietMs;

      if (!empty && !streaming && !uiBusy) {
        clearInterval(interval);
        observer.disconnect();
        resolve(
          Except_error("composer already contains text or attachments; refusing to overwrite it")
        );
        return;
      }

      if (!streaming && !uiBusy && empty && quiet) {
        clearInterval(interval);
        observer.disconnect();
        resolve(Except_ok(null));
        return;
      }

      if (now - start >= maxWaitMs) {
        clearInterval(interval);
        observer.disconnect();
        const details = {
          streaming,
          uiBusy,
          empty,
          quiet,
        };
        const message = `composer did not become ready within ${maxWaitMs}ms (${JSON.stringify(details)})`;
        console.warn(`[Bridge] waitForReadyToSubmit timeout exceeded: ${message}`);
        resolve(Except_error(message));
        return;
      }

      if (streaming || uiBusy) {
        opts.onProgress("Waiting for AI response to finish...");
      } else if (!quiet) {
        opts.onProgress("Waiting for UI animation / rendering to settle...");
      }
    }, 100);
  });
