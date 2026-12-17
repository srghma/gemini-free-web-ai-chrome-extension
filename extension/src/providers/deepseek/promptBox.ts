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

  // Wait for button to become enabled. Large inputs may take 10-30s to process.
  const sendBtn = await waitFor(
    () => {
      const btn = getSendButton(textarea, DEEPSEEK_HINTS);
      return btn && !isDsButtonDisabled(btn) ? btn : null;
    },
    30000,
    200
  );

  if (!sendBtn) {
    throw new Error(
      `[Bridge] DeepSeek submit failed: send button remained disabled after 30s. ` +
        `Input has ${readComposerText(textarea).length} chars. ` +
        `This typically happens with very large inputs that DeepSeek is still processing.`
    );
  }

  sendBtn.click();
  await sleep(200);

  // Verify submission: input should be cleared OR streaming should start
  const inputCleared = readComposerText(textarea).trim().length === 0;
  const streamingStarted = isDeepSeekGenerating() || isNetworkStreaming();

  if (inputCleared || streamingStarted) {
    return true;
  }

  // Fallback: try Enter key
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
  await sleep(200);

  // Verify again
  const inputClearedAfterEnter = readComposerText(textarea).trim().length === 0;
  const streamingStartedAfterEnter = isDeepSeekGenerating() || isNetworkStreaming();

  if (inputClearedAfterEnter || streamingStartedAfterEnter) {
    return true;
  }

  throw new Error(
    `[Bridge] DeepSeek submit failed: button was clicked but submission did not occur. ` +
      `Input still has ${readComposerText(textarea).length} chars.`
  );
}
