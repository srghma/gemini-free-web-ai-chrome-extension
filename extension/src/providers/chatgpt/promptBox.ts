import { Except_error, Except_ok, type Except } from "@core/types";
import { CONFIG } from "../../config";
import type { PromptBoxStatus } from "../../types";
import { getActionButtonsNearInput, getComposerControlsRoot } from "../shared/composer";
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

function getChatGptComposerRoot(input: HTMLElement): HTMLElement {
  return input.closest<HTMLElement>("form, fieldset") ?? getComposerControlsRoot(input);
}

function getChatGptAttachmentElements(input: HTMLElement): HTMLElement[] {
  const root = getChatGptComposerRoot(input);
  const selectors = [
    "[data-composer-attachments]",
    '[data-testid="composer-attachment"]',
    '[data-testid*="attachment" i]',
    '[aria-label*="remove file" i]',
    '[aria-label*="remove attachment" i]',
    '[aria-label*="quitar archivo" i]',
    '[aria-label*="eliminar archivo" i]',
  ];
  return Array.from(root.querySelectorAll<HTMLElement>(selectors.join(","))).filter((el) => {
    if (el.matches("[data-composer-attachments]")) return el.children.length > 0;
    return isVisible(el);
  });
}

function hasChatGptAttachments(input: HTMLElement): boolean {
  return getChatGptAttachmentElements(input).length > 0;
}

export function getChatGptSendButton(): HTMLButtonElement | null {
  const input = getChatGptInput();
  if (!input) return null;
  const root = getChatGptComposerRoot(input);
  const candidates = Array.from(
    root.querySelectorAll<HTMLButtonElement>(
      'button[data-testid="send-button"], button[aria-label*="Send prompt" i], button[aria-label*="Enviar" i], button[type="submit"]'
    )
  );
  const explicit = candidates.find((btn) => isVisible(btn));
  if (explicit) return explicit;

  const controls = getActionButtonsNearInput(input);
  for (let i = controls.length - 1; i >= 0; i -= 1) {
    const control = controls[i];
    if (!(control instanceof HTMLButtonElement)) continue;
    const aria = (control.getAttribute("aria-label") || "").toLowerCase();
    if (aria.includes("send") || aria.includes("enviar")) return control as HTMLButtonElement;
  }
  return (
    ([...controls]
      .reverse()
      .find(
        (control) =>
          control instanceof HTMLButtonElement &&
          (control.querySelector(".icon-primary-action") ||
            control.classList.contains("bg-composer-primary"))
      ) as HTMLButtonElement | undefined) ?? null
  );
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
  onProgress: (msg: string) => void,
  timeoutMs = 30000
): Promise<Except<string, null>> {
  const input = getChatGptInput();
  if (!input) return Except_error("ChatGPT composer was not found");
  const observeTarget =
    input.closest<HTMLElement>("form") ??
    input.parentElement?.parentElement?.parentElement ??
    input;

  const ready = await waitForReadyToSubmit({
    minQuietMs: CONFIG.turnSettledMs,
    maxWaitMs: timeoutMs,
    observeTarget,
    isNetworkStreaming,
    isUiGenerating: isChatGptGenerating,
    isInputEmpty: () => {
      const hasAttachments = hasChatGptAttachments(input);
      return readComposerText(input).trim().length === 0 && !hasAttachments;
    },
    onProgress,
  });

  if (ready.t === "error") return ready;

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
    200,
    (elapsedMs) =>
      onProgress(`Waiting for send button to enable... (${Math.ceil(elapsedMs / 1000)}s)`)
  );

  if (!sendBtn) {
    const inputText = readComposerText(input).trim();
    const currentButton = getChatGptSendButton();
    const attachmentCount = getChatGptAttachmentElements(input).length;
    return Except_error(
      `send button remained disabled after 30s. ` +
        `Input has ${inputText.length} chars, ${attachmentCount} detected attachment(s), ` +
        `send button ${currentButton ? "disabled" : "not found"}. ` +
        `This typically happens with very large pastes that ChatGPT is still processing.`
    );
  }

  sendBtn.click();
  const submitted = await waitFor(
    () => {
      const hasAttachments = hasChatGptAttachments(input);
      return (readComposerText(input).trim().length === 0 && !hasAttachments) ||
        isChatGptGenerating() ||
        isNetworkStreaming()
        ? true
        : null;
    },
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
