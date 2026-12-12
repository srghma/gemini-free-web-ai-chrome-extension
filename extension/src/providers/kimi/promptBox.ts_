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

const KIMI_HINTS: ButtonHints = {
  sendClassRe: /send|submit|primary/i,
  extraDisabledClasses: [],
  stopIconSelector: '[data-icon*="stop" i], [class*="stop" i]',
};

export function getKimiTextarea(): HTMLElement | null {
  const candidates: Array<HTMLElement | null> = [
    document.querySelector<HTMLElement>('div[contenteditable="true"][role="textbox"]'),
    document.querySelector<HTMLElement>('textarea[placeholder*="Kimi" i]'),
    document.querySelector<HTMLElement>('textarea[placeholder*="输入" i]'),
    document.querySelector<HTMLElement>('div[contenteditable="true"]'),
    ...Array.from(document.querySelectorAll<HTMLElement>("textarea")),
  ];
  return (
    (candidates.find((el) => el && isVisible(el)) as HTMLElement | undefined) ??
    (candidates.find(Boolean) as HTMLElement | undefined) ??
    null
  );
}

export function isKimiGenerating(): boolean {
  return isGenerating(getKimiTextarea(), KIMI_HINTS);
}

export function getKimiPromptStatus(isNetworkStreaming: boolean): PromptBoxStatus {
  const input = getKimiTextarea();
  const promptText = readComposerText(input);
  const isAiPrinting = isNetworkStreaming || isGenerating(input, KIMI_HINTS);
  const sendBtn = getSendButton(input, KIMI_HINTS);
  return {
    hasText: promptText.trim().length > 0,
    charCount: promptText.length,
    promptText,
    buttonLabel: isAiPrinting ? "Stop" : "Send",
    isButtonDisabled: isButtonDisabled(sendBtn, KIMI_HINTS),
    isAiPrinting,
  };
}

export async function submitKimiPrompt(
  text: string,
  isNetworkStreaming: () => boolean,
  onProgress?: (msg: string) => void,
  timeoutMs = 30000
): Promise<boolean> {
  const ready = await waitForReadyToSubmit({
    minQuietMs: CONFIG.turnSettledMs,
    maxWaitMs: timeoutMs,
    isNetworkStreaming,
    isUiGenerating: () => isGenerating(getKimiTextarea(), KIMI_HINTS),
    isInputEmpty: () => {
      const el = getKimiTextarea();
      return !!el && readComposerText(el).trim().length === 0;
    },
    onProgress,
  });
  if (!ready) {
    console.warn("[Bridge] Kimi submitPrompt aborted: input was not ready");
    return false;
  }
  const input = getKimiTextarea();
  if (!input) return false;

  setFormControlValue(input, text);
  await sleep(120);

  const sendBtn =
    (await waitFor(
      () => {
        const btn = getSendButton(input, KIMI_HINTS);
        return btn && !isButtonDisabled(btn, KIMI_HINTS) ? btn : null;
      },
      1500,
      50
    )) || getSendButton(input, KIMI_HINTS);

  if (sendBtn && !isButtonDisabled(sendBtn, KIMI_HINTS)) {
    sendBtn.click();
    await sleep(150);
    if (readComposerText(input).trim().length === 0) return true;
  }

  input.dispatchEvent(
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
