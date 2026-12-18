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

/**
 * Localized labels for the DeepSeek "Continue" button that appears after a
 * transient server error. The button renders as a `.ds-button` with the text
 * in `.ds-button__content`:
 *
 *   <div role="button" class="ds-button ds-button--outlinedNeutral ...">
 *     <div class="ds-button__background"></div>
 *     <div class="ds-button__border"></div>
 *     <span class="ds-button__content">Continuar</span>
 *   </div>
 */
const CONTINUE_BUTTON_LABELS = new Set([
  "continuar",
  "continue",
  "продолжить",
  "继续",
  "繼續",
  "continuer",
  "fortfahren",
  "続ける",
  "계속",
]);

export function findDeepSeekContinueButton(): HTMLElement | null {
  const buttons = Array.from(
    document.querySelectorAll<HTMLElement>('.ds-button, [role="button"].ds-button')
  );
  for (const btn of buttons) {
    if (!isVisible(btn)) continue;
    const contentEl = btn.querySelector<HTMLElement>(".ds-button__content");
    const text = (contentEl?.textContent || btn.textContent || "").trim().toLowerCase();
    if (CONTINUE_BUTTON_LABELS.has(text)) return btn;
  }
  return null;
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
  onProgress: (msg: string) => void,
  timeoutMs = 30000
): Promise<Except<string, null>> {
  const textarea = getDeepSeekTextarea();
  if (!textarea) return Except_error("DeepSeek composer was not found");

  const ready = await waitForReadyToSubmit({
    minQuietMs: CONFIG.turnSettledMs,
    maxWaitMs: timeoutMs,
    observeTarget: getComposerControlsRoot(textarea),
    isNetworkStreaming,
    isUiGenerating: isDeepSeekGenerating,
    isInputEmpty: () => {
      return readComposerText(textarea).trim().length === 0;
    },
    onProgress,
  });

  if (ready.t === "error") return ready;

  setFormControlValue(textarea, text);
  await sleep(120);

  // Wait for button to become enabled. Large inputs may take 10-30s to process.
  const sendBtn = await waitFor(
    () => {
      const btn = getSendButton(textarea, DEEPSEEK_HINTS);
      return btn && !isDsButtonDisabled(btn) ? btn : null;
    },
    30000,
    200,
    (elapsedMs) =>
      onProgress(`Waiting for send button to enable... (${Math.ceil(elapsedMs / 1000)}s)`)
  );

  if (!sendBtn) {
    return Except_error(
      `send button remained disabled after 30s. ` +
        `Input has ${readComposerText(textarea).length} chars. ` +
        `This typically happens with very large inputs that DeepSeek is still processing.`
    );
  }

  sendBtn.click();
  const submitted = await waitFor(
    () =>
      readComposerText(textarea).trim().length === 0 ||
      isDeepSeekGenerating() ||
      isNetworkStreaming()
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
      `Input still has ${readComposerText(textarea).length} chars.`
  );
}
