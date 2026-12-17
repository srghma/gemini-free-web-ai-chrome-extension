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

export function getChatGptInput(): HTMLElement | null {
  const candidates = [
    document.querySelector<HTMLElement>("#prompt-textarea"),
    document.querySelector<HTMLElement>('form [contenteditable="true"].ProseMirror'),
    document.querySelector<HTMLElement>('form textarea[name="prompt-textarea"]'),
    document.querySelector<HTMLElement>("main form textarea"),
  ];
  return candidates.find((el) => el && isVisible(el)) ?? candidates.find(Boolean) ?? null;
}

export function getChatGptStopButton(): HTMLButtonElement | null {
  const candidates = Array.from(
    document.querySelectorAll<HTMLButtonElement>(
      'button[data-testid="stop-button"], button[aria-label*="Stop streaming" i], button[aria-label*="Stop generating" i], button[aria-label="Stop"]'
    )
  );
  return candidates.find((btn) => isVisible(btn)) ?? null;
}

export function getChatGptSendButton(): HTMLButtonElement | null {
  const candidates = Array.from(
    document.querySelectorAll<HTMLButtonElement>(
      'button[data-testid="send-button"], button[aria-label*="Send prompt" i], form button[type="submit"]'
    )
  );
  return candidates.find((btn) => isVisible(btn)) ?? null;
}

export function isChatGptGenerating(): boolean {
  if (getChatGptStopButton()) return true;
  if (document.querySelector(".result-streaming, [data-is-streaming='true']")) return true;
  return false;
}

export function getChatGptPromptStatus(isNetworkStreaming: boolean): PromptBoxStatus {
  const input = getChatGptInput();
  const promptText = readComposerText(input);
  const isAiPrinting = isNetworkStreaming || isChatGptGenerating();
  const sendBtn = getChatGptSendButton();
  const isButtonDisabled =
    !sendBtn || sendBtn.disabled || sendBtn.getAttribute("aria-disabled") === "true";

  return {
    hasText: promptText.trim().length > 0,
    charCount: promptText.length,
    promptText,
    buttonLabel: isAiPrinting ? "Stop" : "Send",
    isButtonDisabled,
    isAiPrinting,
  };
}

export async function submitChatGptPrompt(
  text: string,
  isNetworkStreaming: () => boolean,
  onProgress?: (msg: string) => void,
  timeoutMs = 30000
): Promise<boolean> {
  const ready = await waitForReadyToSubmit({
    minQuietMs: CONFIG.turnSettledMs,
    maxWaitMs: timeoutMs,
    isNetworkStreaming,
    isUiGenerating: isChatGptGenerating,
    isInputEmpty: () => {
      const el = getChatGptInput();
      const hasAttachments = Boolean(document.querySelector("[data-composer-attachments] button"));
      return !!el && readComposerText(el).trim().length === 0 && !hasAttachments;
    },
    onProgress,
  });

  if (!ready) {
    console.warn("[Bridge] ChatGPT submitPrompt aborted: composer was not ready");
    return false;
  }

  const input = getChatGptInput();
  if (!input) return false;

  setFormControlValue(input, text);
  await sleep(120);

  // Wait for button to become enabled. Large pastes may take 10-30s to process.
  const sendBtn = await waitFor(
    () => {
      const btn = getChatGptSendButton();
      if (btn && !btn.disabled && btn.getAttribute("aria-disabled") !== "true") {
        return btn;
      }
      return null;
    },
    30000,
    200
  );

  if (!sendBtn) {
    const hasAttachments = Boolean(document.querySelector("[data-composer-attachments] button"));
    const inputText = readComposerText(input).trim();
    throw new Error(
      `[Bridge] ChatGPT submit failed: send button remained disabled after 30s. ` +
        `Input has ${inputText.length} chars and ${hasAttachments ? "" : "no "}attachments. ` +
        `This typically happens with very large pastes that ChatGPT is still processing.`
    );
  }

  sendBtn.click();
  await sleep(200);

  // Verify submission: input should be cleared OR streaming should start
  const hasAttachments = Boolean(document.querySelector("[data-composer-attachments] button"));
  const inputCleared = readComposerText(input).trim().length === 0 && !hasAttachments;
  const streamingStarted = isChatGptGenerating() || isNetworkStreaming();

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
  const inputClearedAfterEnter = readComposerText(input).trim().length === 0 && !hasAttachments;
  const streamingStartedAfterEnter = isChatGptGenerating() || isNetworkStreaming();

  if (inputClearedAfterEnter || streamingStartedAfterEnter) {
    return true;
  }

  throw new Error(
    `[Bridge] ChatGPT submit failed: button was clicked but submission did not occur. ` +
      `Input still has ${readComposerText(input).length} chars and ${hasAttachments ? "" : "no "}attachments.`
  );
}
