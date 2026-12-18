import { type Except, Except_error, Except_ok } from "@core/types";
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
  getComposerControlsRoot,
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
  onProgress: (msg: string) => void,
  timeoutMs = 30000
): Promise<Except<string, null>> {
  const input = getQwenTextarea();
  if (!input) return Except_error("Qwen composer was not found");

  const ready = await waitForReadyToSubmit({
    minQuietMs: CONFIG.turnSettledMs,
    maxWaitMs: timeoutMs,
    observeTarget: getComposerControlsRoot(input),
    isNetworkStreaming,
    isUiGenerating: () => isGenerating(input, QWEN_HINTS),
    isInputEmpty: () => readComposerText(input).trim().length === 0,
    onProgress,
  });
  if (ready.t === "error") return ready;
  setFormControlValue(input, text);
  await sleep(120);

  // Wait for button to become enabled. Large inputs may take 10-30s to process.
  const sendBtn = await waitFor(
    () => {
      const btn = getSendButton(input, QWEN_HINTS);
      return btn && !isButtonDisabled(btn, QWEN_HINTS) ? btn : null;
    },
    30000,
    200,
    (elapsedMs) =>
      onProgress(`Waiting for send button to enable... (${Math.ceil(elapsedMs / 1000)}s)`)
  );

  if (!sendBtn) {
    return Except_error(
      `send button remained disabled after 30s. ` +
        `Input has ${readComposerText(input).length} chars. ` +
        `This typically happens with very large inputs that Qwen is still processing.`
    );
  }

  sendBtn.click();
  const submitted = await waitFor(
    () =>
      readComposerText(input).trim().length === 0 || isQwenGenerating() || isNetworkStreaming()
        ? true
        : null,
    5000,
    100,
    () => undefined
  );

  if (submitted) {
    return Except_ok(null);
  }

  return Except_error(
    `send was clicked but no submission was observed within 5s. ` +
      `Input still has ${readComposerText(input).length} chars.`
  );
}
