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
import {
  type ButtonHints,
  getSendButton,
  isButtonDisabled,
  isGenerating,
} from "../shared/composer";

export function getDeepSeekTextarea(): HTMLTextAreaElement | null {
  const candidates = [
    document.querySelector<HTMLTextAreaElement>("textarea#chat-input"),
    document.querySelector<HTMLTextAreaElement>('textarea[placeholder*="DeepSeek" i]'),
    ...Array.from(document.querySelectorAll<HTMLTextAreaElement>("textarea")),
  ];
  return candidates.find((el) => el && isVisible(el)) ?? candidates.find(Boolean) ?? null;
}

const DEEPSEEK_HINTS: ButtonHints = {
  sendClassRe: /send|submit|ds-icon-button|ds-button--primary|_7436101/i,
  extraDisabledClasses: ["ds-button--disabled"],
  stopIconSelector: 'rect, [data-icon*="stop" i]',
};

export function isDeepSeekGenerating(): boolean {
  return isGenerating(getDeepSeekTextarea(), DEEPSEEK_HINTS);
}

function isDsButtonDisabled(btn: HTMLElement | null): boolean {
  return isButtonDisabled(btn, DEEPSEEK_HINTS);
}

export function getDeepSeekPromptStatus(isNetworkStreaming: boolean): PromptBoxStatus {
  const textarea = getDeepSeekTextarea();
  const promptText = readComposerText(textarea);
  const isAiPrinting = isNetworkStreaming || isDeepSeekGenerating();
  const sendBtn = getSendButton(textarea, DEEPSEEK_HINTS);

  return {
    hasText: promptText.trim().length > 0,
    charCount: promptText.length,
    promptText,
    buttonLabel: isAiPrinting ? "Stop" : "Send",
    isButtonDisabled: isDsButtonDisabled(sendBtn),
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
        const btn = getSendButton(textarea, DEEPSEEK_HINTS);
        return btn && !isDsButtonDisabled(btn) ? btn : null;
      },
      1500,
      50
    )) || getSendButton(textarea, DEEPSEEK_HINTS);

  if (sendBtn && !isDsButtonDisabled(sendBtn)) {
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
