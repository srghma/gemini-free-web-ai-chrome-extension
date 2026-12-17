import { Except_error, Except_ok, type Except } from "@core/types";
import { CONFIG } from "../../config";
import type { PromptBoxStatus } from "../../types";
import { isVisible, waitForReadyToSubmit } from "../../utils/dom";
import { setAngularInputValue, setAngularValue, sleep, waitFor } from "./angular";

const PROMPT_TEXTAREA_SELECTORS =
  'ms-prompt-box textarea[formcontrolname="promptText"], ms-prompt-box textarea.textarea, textarea[aria-label*="prompt" i], ms-prompt-box [contenteditable="true"], div.ql-editor[contenteditable="true"]';

const FUNCTION_RESPONSE_INPUT_SELECTORS =
  'input[aria-label*="function response" i], textarea[aria-label*="function response" i], input[placeholder*="function response" i], textarea[placeholder*="function response" i]';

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

interface PendingFnResponseBox {
  input: HTMLInputElement | HTMLTextAreaElement;
  sendBtn: HTMLButtonElement;
}

const isButtonEnabled = (btn: HTMLButtonElement): boolean =>
  !btn.disabled &&
  btn.getAttribute("aria-disabled") !== "true" &&
  !btn.classList.contains("invalid");

export const findPendingFunctionResponseBox = (): PendingFnResponseBox | null => {
  const inputs = Array.from(
    document.querySelectorAll<HTMLInputElement | HTMLTextAreaElement>(
      FUNCTION_RESPONSE_INPUT_SELECTORS
    )
  ).filter((el) => isVisible(el));

  for (let i = inputs.length - 1; i >= 0; i -= 1) {
    const input = inputs[i];
    if (!input) continue;
    const scope =
      input.closest("form") ??
      input.closest("ms-function-call-chunk") ??
      input.closest("ms-chat-turn") ??
      input.parentElement?.parentElement;
    if (!scope) continue;
    const sendBtn = Array.from(scope.querySelectorAll<HTMLButtonElement>("button")).find(
      (b) =>
        !b.classList.contains("rerun-button") &&
        (b.classList.contains("ms-button-primary") || /\bsend\b/i.test(b.textContent || ""))
    );
    if (sendBtn && isVisible(sendBtn)) {
      return { input, sendBtn };
    }
  }
  return null;
};

const submitFunctionResponse = async (
  box: PendingFnResponseBox,
  text: string
): Promise<Except<string, null>> => {
  const candidates = [JSON.stringify({ output: text }), text];
  for (const val of candidates) {
    setAngularInputValue(box.input, val);
    const enabled = await waitFor(
      () => (isButtonEnabled(box.sendBtn) ? box.sendBtn : null),
      1500,
      40,
      () => undefined
    );
    if (enabled) {
      enabled.click();
      await sleep(150);
      return Except_ok(null);
    }
  }
  return Except_error("function response Send button stayed disabled");
};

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
  const fnBox = findPendingFunctionResponseBox();

  const labelEl = runBtn?.querySelector<HTMLElement>(".run-button-label");
  const rawLabel = (labelEl?.textContent || runBtn?.textContent || "").trim();
  const isAiPrinting = isNetworkStreaming || isRunButtonLoading(runBtn);
  const promptText = fnBox ? fnBox.input.value : (textarea?.value ?? "");
  const charCount = promptText.length;
  const isButtonDisabled = fnBox
    ? false
    : !runBtn || runBtn.getAttribute("aria-disabled") === "true" || !!runBtn.disabled;

  return {
    hasText: charCount > 0,
    charCount,
    promptText,
    buttonLabel: isAiPrinting ? "Stop" : fnBox ? "Send" : rawLabel.split("\n")[0] || "Run",
    isButtonDisabled,
    isAiPrinting,
  };
};

export const submitPrompt = async (
  text: string,
  isNetworkStreaming: () => boolean,
  onProgress: (msg: string) => void,
  timeoutMs = 30000
): Promise<Except<string, null>> => {
  const pendingResponse = findPendingFunctionResponseBox();
  const promptTextarea = getPromptTextarea();
  const observeInput = pendingResponse?.input ?? promptTextarea;
  if (!observeInput) return Except_error("AI Studio composer was not found");
  const observeTarget =
    observeInput.closest<HTMLElement>(
      "form, ms-function-call-chunk, ms-chat-turn, ms-prompt-box"
    ) ?? observeInput;
  const isReady = await waitForReadyToSubmit({
    minQuietMs: CONFIG.turnSettledMs,
    maxWaitMs: timeoutMs,
    observeTarget,
    isNetworkStreaming,
    isUiGenerating: () => isRunButtonLoading(),
    isInputEmpty: () => {
      const fnBox = findPendingFunctionResponseBox();
      if (fnBox) return fnBox.input.value.trim().length === 0;
      const textarea = getPromptTextarea();
      return !!textarea && textarea.value.trim().length === 0;
    },
    onBeforeCheck: () => {
      closeAnyPaidApiKeyDialog();
    },
    onProgress,
  });

  if (isReady.t === "error") return isReady;

  const fnBox = findPendingFunctionResponseBox();
  if (fnBox) {
    return submitFunctionResponse(fnBox, text);
  }

  const promptInput = getPromptTextarea();
  if (!promptInput) return Except_error("AI Studio composer was not found");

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
      50,
      () => undefined
    )) || getSubmitButton();

  if (
    runBtn &&
    !runBtn.disabled &&
    runBtn.getAttribute("aria-disabled") !== "true" &&
    !isRunButtonLoading(runBtn)
  ) {
    runBtn.click();
    await sleep(150);
    if (!promptInput.value || promptInput.value !== text) return Except_ok(null);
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
  return Except_error("send button was unavailable and Enter did not submit the prompt");
};
