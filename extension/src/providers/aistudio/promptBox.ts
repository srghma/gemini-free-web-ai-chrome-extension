import { CONFIG } from "../../config";
import type { PromptBoxStatus } from "../../types";
import { waitForReadyToSubmit } from "../../utils/dom";
import { setAngularValue, sleep, waitFor } from "./angular";

const PROMPT_TEXTAREA_SELECTORS =
  'ms-prompt-box textarea[formcontrolname="promptText"], ms-prompt-box textarea.textarea, textarea[aria-label*="prompt" i], ms-prompt-box [contenteditable="true"], div.ql-editor[contenteditable="true"]';

const SPINNER_SELECTORS = "mat-progress-spinner, mat-spinner, .mat-mdc-progress-spinner, .spinner";

export const closeAnyPaidApiKeyDialog = (): boolean => {
  const dialog = document.querySelector<HTMLElement>("mat-dialog-container ms-paid-usage-dialog");
  if (dialog) {
    const closeBtn =
      dialog.querySelector<HTMLButtonElement>('button[aria-label="close"], .close-button') ||
      dialog.querySelector<HTMLButtonElement>("button");
    if (closeBtn) {
      closeBtn.click();
      return true;
    }
  }
  return false;
};

export const getPromptTextarea = (): HTMLTextAreaElement | null =>
  document.querySelector<HTMLTextAreaElement>(PROMPT_TEXTAREA_SELECTORS);

export const getSubmitButton = (): HTMLButtonElement | null => {
  const promptBox = document.querySelector<HTMLElement>("ms-prompt-box");
  if (!promptBox) return null;

  const candidates = Array.from(
    promptBox.querySelectorAll<HTMLButtonElement>(
      "button.run-button, button.ctrl-enter-submits, button.ms-button-primary"
    )
  );

  for (const btn of candidates) {
    if (
      btn.closest("ms-paid-api-key-button") ||
      btn.classList.contains("paid-api-key-button") ||
      btn.classList.contains("xap-inline-dialog") ||
      btn.classList.contains("rerun-button") ||
      btn.getAttribute("aria-label")?.toLowerCase().includes("api key") ||
      btn.getAttribute("dialoglabel")
    ) {
      continue;
    }
    return btn;
  }

  return null;
};

export const isRunButtonLoading = (btn?: HTMLButtonElement | null): boolean => {
  const targetBtn = btn ?? getSubmitButton();
  if (!targetBtn) return false;

  const labelEl = targetBtn.querySelector<HTMLElement>(".run-button-label");
  const rawLabel = (labelEl?.textContent || targetBtn.textContent || "").trim().toLowerCase();
  const ariaLabel = (targetBtn.getAttribute("aria-label") || "").toLowerCase();

  const hasStop = rawLabel.includes("stop") || ariaLabel.includes("stop");
  const hasSpinner = !!(
    targetBtn.querySelector(SPINNER_SELECTORS) ||
    document.querySelector(`ms-prompt-box ${SPINNER_SELECTORS}`) ||
    document.querySelector("ms-chat-turn mat-progress-spinner")
  );

  return hasStop || hasSpinner;
};

export const getPromptBoxStatus = (isNetworkStreaming = false): PromptBoxStatus => {
  const textarea = getPromptTextarea();
  const runBtn = getSubmitButton();

  const labelEl = runBtn?.querySelector<HTMLElement>(".run-button-label");
  const rawLabel = (labelEl?.textContent || runBtn?.textContent || "").trim();
  const isAiPrinting = isNetworkStreaming || isRunButtonLoading(runBtn);
  const promptText = textarea?.value ?? "";
  const charCount = promptText.length;
  const isButtonDisabled =
    !runBtn || runBtn.getAttribute("aria-disabled") === "true" || !!runBtn.disabled;

  return {
    hasText: charCount > 0,
    charCount,
    promptText,
    buttonLabel: isAiPrinting ? "Stop" : rawLabel.split("\n")[0] || "Run",
    isButtonDisabled,
    isAiPrinting,
  };
};

export const submitPrompt = async (
  text: string,
  isNetworkStreaming: () => boolean,
  onProgress?: (msg: string) => void,
  timeoutMs = 30000
): Promise<boolean> => {
  const isReady = await waitForReadyToSubmit({
    minQuietMs: CONFIG.turnSettledMs,
    maxWaitMs: timeoutMs,
    isNetworkStreaming,
    isUiGenerating: () => isRunButtonLoading(),
    isInputEmpty: () => {
      const textarea = getPromptTextarea();
      return !!textarea && textarea.value.trim().length === 0;
    },
    onBeforeCheck: () => {
      closeAnyPaidApiKeyDialog();
    },
    onProgress,
  });

  if (!isReady) {
    console.warn("[Bridge] AI Studio submitPrompt aborted: prompt box was not ready");
    return false;
  }

  const promptInput = getPromptTextarea();
  if (!promptInput) return false;

  setAngularValue(promptInput, text);

  const runBtn =
    (await waitFor(
      () => {
        const btn = getSubmitButton();
        if (
          btn &&
          !btn.disabled &&
          btn.getAttribute("aria-disabled") !== "true" &&
          !isRunButtonLoading(btn)
        ) {
          return btn;
        }
        return null;
      },
      1200,
      50
    )) || getSubmitButton();

  if (
    runBtn &&
    !runBtn.disabled &&
    runBtn.getAttribute("aria-disabled") !== "true" &&
    !isRunButtonLoading(runBtn)
  ) {
    runBtn.click();
    await sleep(150);
    if (!promptInput.value || promptInput.value !== text) return true;
  }

  promptInput.dispatchEvent(
    new KeyboardEvent("keydown", {
      key: "Enter",
      code: "Enter",
      keyCode: 13,
      which: 13,
      ctrlKey: true,
      bubbles: true,
      cancelable: true,
    })
  );
  return true;
};
