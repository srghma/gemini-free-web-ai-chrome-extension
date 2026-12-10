import { CONFIG } from "../../config";
import type { PromptBoxStatus } from "../../types";
import {
  isVisible,
  readComposerText,
  setFormControlValue,
  sleep,
  waitFor,
  waitForReadyToSubmit,
} from "../../utils/dom";

export function getDeepSeekTextarea(): HTMLTextAreaElement | null {
  const candidates = [
    document.querySelector<HTMLTextAreaElement>("textarea#chat-input"),
    document.querySelector<HTMLTextAreaElement>('textarea[placeholder*="DeepSeek" i]'),
    ...Array.from(document.querySelectorAll<HTMLTextAreaElement>("textarea")),
  ];
  return candidates.find((el) => el && isVisible(el)) ?? candidates.find(Boolean) ?? null;
}

function getActionButtonsNearInput(): HTMLElement[] {
  const textarea = getDeepSeekTextarea();
  const root = textarea?.closest("form") || textarea?.parentElement?.parentElement || document.body;
  return Array.from(root.querySelectorAll<HTMLElement>('button, div[role="button"]')).filter((el) =>
    isVisible(el)
  );
}

export function isDeepSeekGenerating(): boolean {
  const buttons = getActionButtonsNearInput();
  for (const btn of buttons) {
    const aria = (btn.getAttribute("aria-label") || "").toLowerCase();
    const text = (btn.textContent || "").trim().toLowerCase();
    if (aria.includes("stop") || aria.includes("停止") || text === "stop") {
      return true;
    }
    if (btn.querySelector('rect, [data-icon*="stop" i]')) {
      return true;
    }
  }
  return false;
}

export function getDeepSeekSendButton(): HTMLElement | null {
  const buttons = getActionButtonsNearInput();
  for (let i = buttons.length - 1; i >= 0; i -= 1) {
    const btn = buttons[i];
    if (!btn) continue;
    const aria = (btn.getAttribute("aria-label") || "").toLowerCase();
    if (aria.includes("send") || aria.includes("发送")) return btn;
    if (btn.querySelector("svg") && !btn.querySelector("rect")) {
      const cls = btn.className || "";
      if (
        /send|submit|ds-icon-button|ds-button--primary|_7436101/i.test(cls) ||
        btn.getAttribute("role") === "button"
      ) {
        return btn;
      }
    }
  }
  return null;
}

function isButtonDisabled(btn: HTMLElement | null): boolean {
  if (!btn) return true;
  if (btn instanceof HTMLButtonElement && btn.disabled) return true;
  return (
    btn.getAttribute("aria-disabled") === "true" ||
    btn.classList.contains("disabled") ||
    btn.classList.contains("ds-button--disabled")
  );
}

export function getDeepSeekPromptStatus(isNetworkStreaming: boolean): PromptBoxStatus {
  const textarea = getDeepSeekTextarea();
  const promptText = readComposerText(textarea);
  const isAiPrinting = isNetworkStreaming || isDeepSeekGenerating();
  const sendBtn = getDeepSeekSendButton();

  return {
    hasText: promptText.trim().length > 0,
    charCount: promptText.length,
    promptText,
    buttonLabel: isAiPrinting ? "Stop" : "Send",
    isButtonDisabled: isButtonDisabled(sendBtn),
    isAiPrinting,
  };
}

export async function submitDeepSeekPrompt(
  text: string,
  isNetworkStreaming: () => boolean,
  onProgress?: (msg: string) => void,
  timeoutMs = 30000
): Promise<boolean> {
  const ready = await waitForReadyToSubmit({
    minQuietMs: CONFIG.turnSettledMs,
    maxWaitMs: timeoutMs,
    isNetworkStreaming,
    isUiGenerating: isDeepSeekGenerating,
    isInputEmpty: () => {
      const el = getDeepSeekTextarea();
      return !!el && readComposerText(el).trim().length === 0;
    },
    onProgress,
  });

  if (!ready) {
    console.warn("[Bridge] DeepSeek submitPrompt aborted: input was not ready");
    return false;
  }

  const textarea = getDeepSeekTextarea();
  if (!textarea) return false;

  setFormControlValue(textarea, text);
  await sleep(120);

  const sendBtn =
    (await waitFor(
      () => {
        const btn = getDeepSeekSendButton();
        return btn && !isButtonDisabled(btn) ? btn : null;
      },
      1500,
      50
    )) || getDeepSeekSendButton();

  if (sendBtn && !isButtonDisabled(sendBtn)) {
    sendBtn.click();
    await sleep(150);
    if (readComposerText(textarea).trim().length === 0) return true;
  }

  textarea.dispatchEvent(
    new KeyboardEvent("keydown", {
      key: "Enter",
      code: "Enter",
      keyCode: 13,
      which: 13,
      bubbles: true,
      cancelable: true,
    })
  );
  return true;
}
