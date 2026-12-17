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

const QWEN_HINTS: ButtonHints = {
  sendClassRe: /send|submit|primary/i,
  extraDisabledClasses: ["disabled"],
  stopIconSelector: '[data-icon*="stop" i], [class*="stop" i]',
};

export function getQwenTextarea(): HTMLElement | null {
  const candidates: Array<HTMLElement | null> = [
    document.querySelector<HTMLElement>('textarea[placeholder*="Qwen" i]'),
    document.querySelector<HTMLElement>("textarea"),
    document.querySelector<HTMLElement>('div[contenteditable="true"][role="textbox"]'),
    document.querySelector<HTMLElement>('div[contenteditable="true"]'),
  ];
  return (
    (candidates.find((el) => el && isVisible(el)) as HTMLElement | undefined) ??
    (candidates.find(Boolean) as HTMLElement | undefined) ??
    null
  );
}

export function isQwenGenerating(): boolean {
  return isGenerating(getQwenTextarea(), QWEN_HINTS);
}

export function getQwenPromptStatus(isNetworkStreaming: boolean): PromptBoxStatus {
  const input = getQwenTextarea();
  const promptText = readComposerText(input);
  const isAiPrinting = isNetworkStreaming || isGenerating(input, QWEN_HINTS);
  const sendBtn = getSendButton(input, QWEN_HINTS);
  return {
    hasText: promptText.trim().length > 0,
    charCount: promptText.length,
    promptText,
    buttonLabel: isAiPrinting ? "Stop" : "Send",
    isButtonDisabled: isButtonDisabled(sendBtn, QWEN_HINTS),
    isAiPrinting,
  };
}

export async function submitQwenPrompt(
  text: string,
  isNetworkStreaming: () => boolean,
  onProgress?: (msg: string) => void,
  timeoutMs = 30000
): Promise<boolean> {
  const ready = await waitForReadyToSubmit({
    minQuietMs: CONFIG.turnSettledMs,
    maxWaitMs: timeoutMs,
    isNetworkStreaming,
    isUiGenerating: () => isGenerating(getQwenTextarea(), QWEN_HINTS),
    isInputEmpty: () => {
      const el = getQwenTextarea();
      return !!el && readComposerText(el).trim().length === 0;
    },
    onProgress,
  });
  if (!ready) {
    console.warn("[Bridge] Qwen submitPrompt aborted: input was not ready");
    return false;
  }
  const input = getQwenTextarea();
  if (!input) return false;

  setFormControlValue(input, text);
  await sleep(120);

  // Wait for button to become enabled. Large inputs may take 10-30s to process.
  const sendBtn = await waitFor(
    () => {
      const btn = getSendButton(input, QWEN_HINTS);
      return btn && !isButtonDisabled(btn, QWEN_HINTS) ? btn : null;
    },
    30000,
    200
  );

  if (!sendBtn) {
    throw new Error(
      `[Bridge] Qwen submit failed: send button remained disabled after 30s. ` +
        `Input has ${readComposerText(input).length} chars. ` +
        `This typically happens with very large inputs that Qwen is still processing.`
    );
  }

  sendBtn.click();
  await sleep(200);

  // Verify submission: input should be cleared OR streaming should start
  const inputCleared = readComposerText(input).trim().length === 0;
  const streamingStarted = isQwenGenerating() || isNetworkStreaming();

  if (inputCleared || streamingStarted) {
    return true;
  }

  // Fallback: try Enter key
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
  await sleep(200);

  // Verify again
  const inputClearedAfterEnter = readComposerText(input).trim().length === 0;
  const streamingStartedAfterEnter = isQwenGenerating() || isNetworkStreaming();

  if (inputClearedAfterEnter || streamingStartedAfterEnter) {
    return true;
  }

  throw new Error(
    `[Bridge] Qwen submit failed: button was clicked but submission did not occur. ` +
      `Input still has ${readComposerText(input).length} chars.`
  );
}
