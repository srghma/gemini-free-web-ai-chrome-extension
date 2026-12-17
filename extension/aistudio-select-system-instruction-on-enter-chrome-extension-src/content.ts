import { CANONICAL_TOOL_DECLARATIONS } from "../src/shared/toolCallSchemas";

interface ExtensionSettings {
  systemInstructionIndex: number | null;
  defaultThinkingLevel: string;
  enableFunctionCalling: boolean;
}

(() => {
  const DEFAULTS: ExtensionSettings = {
    systemInstructionIndex: null,
    defaultThinkingLevel: "",
    enableFunctionCalling: false,
  };

  const EMBEDDED_FUNCTIONS_JSON = JSON.stringify(CANONICAL_TOOL_DECLARATIONS, null, 2);

  const sleep = (ms: number): Promise<void> => new Promise((resolve) => setTimeout(resolve, ms));

  const isVisible = (el: Element | null | undefined): el is HTMLElement => {
    if (!(el instanceof HTMLElement)) return false;

    // Handle display:contents hosts like ms-edit-function-declarations-dialog
    // by checking the actual visible container inside
    if (el.tagName === "MS-EDIT-FUNCTION-DECLARATIONS-DIALOG") {
      const panel =
        el.querySelector("mat-dialog-container") || document.querySelector("mat-dialog-container");
      if (panel instanceof HTMLElement) {
        const rect = panel.getBoundingClientRect();
        return rect.width > 0 && rect.height > 0;
      }
    }

    const style = getComputedStyle(el);
    if (style.display === "none" || style.visibility === "hidden") return false;
    const rect = el.getBoundingClientRect();
    return rect.width > 0 || rect.height > 0;
  };

  const waitFor = async <T>(
    predicate: () => T | null | undefined,
    timeout = 7000,
    step = 50
  ): Promise<T | null> => {
    const start = Date.now();
    while (Date.now() - start < timeout) {
      const result = predicate();
      if (result) return result;
      await sleep(step);
    }
    return null;
  };

  const waitForEl = (selector: string, timeout = 7000): Promise<HTMLElement | null> =>
    waitFor(
      () => {
        const el = document.querySelector(selector);
        return isVisible(el) ? el : null;
      },
      timeout,
      50
    );

  const waitForOverlayClosed = () =>
    waitFor(() => !document.querySelector(".cdk-overlay-pane mat-option"), 2000, 50);

  const closeOverlay = async (): Promise<void> => {
    const backdrop = document.querySelector<HTMLElement>(".cdk-overlay-backdrop");
    if (backdrop) {
      backdrop.click();
    } else {
      document.dispatchEvent(
        new KeyboardEvent("keydown", { key: "Escape", code: "Escape", bubbles: true })
      );
      document.body.click();
    }
    await waitForOverlayClosed();
  };

  const closeSystemInstructionsPanel = (): void => {
    const byLabel = document.querySelector<HTMLElement>(
      'button[aria-label="Close panel"], button[aria-label="Cerrar panel"]'
    );
    if (isVisible(byLabel)) {
      byLabel.click();
      return;
    }
    const icons = Array.from(document.querySelectorAll("button mat-icon"));
    const closeIcon = icons.find(
      (ic) => ic.textContent?.trim() === "close" && isVisible(ic.closest("button"))
    );
    closeIcon?.closest<HTMLElement>("button")?.click();
  };

  const getOptionLabel = (opt: Element): string => {
    const primary = opt.querySelector(".mdc-list-item__primary-text");
    return ((primary ? primary.textContent : opt.textContent) || "").trim();
  };

  const getSettings = (): Promise<ExtensionSettings> =>
    new Promise((resolve) => {
      void chrome.storage.local.get(DEFAULTS, (res) => resolve(res));
    });

  const setTextareaValue = (textarea: HTMLTextAreaElement, value: string): void => {
    textarea.focus();
    textarea.click();
    if (textarea.readOnly) {
      textarea.readOnly = false;
      textarea.removeAttribute("readonly");
    }
    const setter = Object.getOwnPropertyDescriptor(HTMLTextAreaElement.prototype, "value")?.set;
    if (setter) {
      setter.call(textarea, value);
    } else {
      textarea.value = value;
    }
    textarea.dispatchEvent(new Event("focus", { bubbles: true }));
    textarea.dispatchEvent(
      new InputEvent("beforeinput", {
        bubbles: true,
        inputType: "insertText",
        data: value,
      })
    );
    textarea.dispatchEvent(
      new InputEvent("input", {
        bubbles: true,
        inputType: "insertText",
        data: value,
      })
    );
    textarea.dispatchEvent(new Event("change", { bubbles: true }));
  };

  const ensureRunSettingsOpen = async (errors: string[]): Promise<{ openedPanel: boolean }> => {
    const entry = await waitFor(
      () => {
        const card = document.querySelector<HTMLElement>(
          'button[aria-label="System instructions"], .system-instructions-card'
        );
        if (isVisible(card)) return { type: "card" as const, el: card };

        const thinking = document.querySelector<HTMLElement>(
          'mat-select[aria-label="Thinking Level"]'
        );
        if (isVisible(thinking)) return { type: "thinking" as const, el: thinking };

        const tuneBtn = document.querySelector<HTMLElement>(
          'button[aria-label="Toggle run settings panel"], .runsettings-toggle-button'
        );
        if (isVisible(tuneBtn)) return { type: "tuneBtn" as const, el: tuneBtn };

        if (card) return { type: "card" as const, el: card };
        return null;
      },
      7000,
      50
    );

    if (!entry) {
      errors.push("Run settings panel / System instructions card / tune button not found.");
      return { openedPanel: false };
    }

    if (entry.type === "tuneBtn") {
      entry.el.click();
      await sleep(300);
      return { openedPanel: true };
    }

    return { openedPanel: false };
  };

  const selectSystemInstructionByIndex = async (index: number, errors: string[]): Promise<void> => {
    const card = await waitForEl(
      'button[aria-label="System instructions"], .system-instructions-card',
      4000
    );
    if (!card) {
      errors.push("System instructions card not found.");
      return;
    }

    card.click();
    await sleep(350);

    const presetSelect = await waitFor(
      () => {
        const selects = Array.from(document.querySelectorAll<HTMLElement>("mat-select"));
        return selects.find(
          (s) =>
            isVisible(s) &&
            s.getAttribute("aria-label") !== "Thinking Level" &&
            !/^(low|medium|high|extra high)$/i.test((s.textContent || "").trim()) &&
            !/gemini/i.test(s.textContent || "")
        );
      },
      4000,
      50
    );

    if (!presetSelect) {
      errors.push("System instructions preset dropdown (mat-select) not found.");
      closeSystemInstructionsPanel();
      return;
    }

    presetSelect.click();
    const firstOption = await waitForEl(".cdk-overlay-pane mat-option", 4000);
    if (!firstOption) {
      errors.push("System instructions dropdown options did not open.");
      await closeOverlay();
      closeSystemInstructionsPanel();
      return;
    }

    const panel =
      document.querySelector('.cdk-overlay-pane [role="listbox"]') ||
      document.querySelector(".cdk-overlay-pane");
    const allOptions = panel ? Array.from(panel.querySelectorAll<HTMLElement>("mat-option")) : [];
    const instructionOptions = allOptions.filter(
      (opt) => !/create new instruction/i.test(getOptionLabel(opt))
    );

    const zeroBasedIdx = index - 1;
    const targetOpt = instructionOptions[zeroBasedIdx];
    if (!targetOpt) {
      errors.push(
        `System instruction index ${index} not found (available instructions: ${instructionOptions.length}).`
      );
      await closeOverlay();
    } else {
      targetOpt.click();
      await waitForOverlayClosed();
      await sleep(250);
    }

    closeSystemInstructionsPanel();
    await sleep(250);
  };

  const selectThinkingLevel = async (targetLevel: string, errors: string[]): Promise<void> => {
    const thinkingSelect = await waitForEl('mat-select[aria-label="Thinking Level"]', 4000);
    if (!thinkingSelect) {
      errors.push('Thinking Level dropdown (mat-select[aria-label="Thinking Level"]) not found.');
      return;
    }

    const targetNorm = targetLevel.trim().toLowerCase();
    const currentText = (thinkingSelect.textContent || "").trim().toLowerCase();
    if (currentText === targetNorm) return;

    thinkingSelect.click();
    const optionEl = await waitForEl(".cdk-overlay-pane mat-option", 4000);
    if (!optionEl) {
      errors.push("Thinking Level dropdown options did not open.");
      await closeOverlay();
      return;
    }

    const panel =
      document.querySelector('[role="listbox"][aria-label="Thinking Level"]') ||
      document.querySelector('.cdk-overlay-pane [role="listbox"]') ||
      document.querySelector(".cdk-overlay-pane");
    const options = panel ? Array.from(panel.querySelectorAll<HTMLElement>("mat-option")) : [];

    const match = options.find((opt) => getOptionLabel(opt).toLowerCase() === targetNorm);
    if (!match) {
      const available = options.map(getOptionLabel).filter(Boolean);
      errors.push(
        `Default thinking level "${targetLevel}" not found in dropdown. Available: [${available.join(", ")}]`
      );
      await closeOverlay();
      return;
    }

    if (match.getAttribute("aria-disabled") === "true") {
      errors.push(`Default thinking level "${targetLevel}" is disabled in dropdown.`);
      await closeOverlay();
      return;
    }

    match.click();
    await waitForOverlayClosed();
    await sleep(200);
  };

  const ensureToolsExpanded = async (): Promise<void> => {
    const fcSwitch = document.querySelector<HTMLElement>(
      'button[role="switch"][aria-label="Function calling"]'
    );
    if (isVisible(fcSwitch)) return;
    const expandBtn = document.querySelector<HTMLElement>(
      'button[aria-label="Expand or collapse tools"]'
    );
    if (isVisible(expandBtn)) {
      expandBtn.click();
      await sleep(250);
    }
  };

  const setSwitchState = async (
    ariaLabel: string,
    targetChecked: boolean,
    errors: string[]
  ): Promise<boolean> => {
    const btn = await waitForEl(`button[role="switch"][aria-label="${ariaLabel}"]`, 4000);
    if (!btn) {
      errors.push(`Toggle switch "${ariaLabel}" not found.`);
      return false;
    }
    const isChecked = btn.getAttribute("aria-checked") === "true";
    if (isChecked === targetChecked) return true;

    btn.click();
    const settled = await waitFor(
      () => (btn.getAttribute("aria-checked") === String(targetChecked) ? true : null),
      3000,
      50
    );
    if (!settled) {
      errors.push(`Toggle switch "${ariaLabel}" did not transition to ${String(targetChecked)}.`);
      return false;
    }
    await sleep(200);
    return true;
  };

  const configureFunctionCalling = async (errors: string[]): Promise<void> => {
    await ensureToolsExpanded();

    // Grounding with Google Search is mutually exclusive with Function calling in AI Studio.
    const groundingSwitch = document.querySelector<HTMLElement>(
      'button[role="switch"][aria-label="Grounding with Google Search"]'
    );
    if (groundingSwitch && groundingSwitch.getAttribute("aria-checked") === "true") {
      await setSwitchState("Grounding with Google Search", false, errors);
    }

    const enabled = await setSwitchState("Function calling", true, errors);
    if (!enabled) return;

    const editBtn = await waitFor(
      () => {
        const btn = document.querySelector<HTMLButtonElement>(
          'button[aria-label="Edit function declarations"], button.edit-function-declarations-button'
        );
        if (
          btn &&
          isVisible(btn) &&
          !btn.disabled &&
          btn.getAttribute("aria-disabled") !== "true"
        ) {
          return btn;
        }
        return null;
      },
      3000,
      50
    );

    if (!editBtn) {
      errors.push("Edit function declarations button not found or stayed disabled.");
      return;
    }

    editBtn.click();

    const dialog = await waitForEl("ms-edit-function-declarations-dialog", 4000);
    if (!dialog) {
      errors.push("Function declarations edit dialog did not open.");
      return;
    }

    const codeEditorTab = Array.from(
      dialog.querySelectorAll<HTMLButtonElement>('button[role="tab"]')
    ).find((b) => /code editor/i.test(b.textContent || ""));
    if (codeEditorTab && codeEditorTab.getAttribute("aria-selected") !== "true") {
      codeEditorTab.click();
      await sleep(150);
    }

    const textarea = await waitFor(
      () => {
        const ta = dialog.querySelector<HTMLTextAreaElement>("ms-text-editor textarea, textarea");
        return ta && isVisible(ta) ? ta : null;
      },
      3000,
      50
    );
    if (!textarea) {
      errors.push("Code Editor textarea not found inside function declarations dialog.");
      dialog.querySelector<HTMLButtonElement>('button[aria-label="close"]')?.click();
      return;
    }

    setTextareaValue(textarea, EMBEDDED_FUNCTIONS_JSON);
    await sleep(250);

    const dialogError = dialog.querySelector<HTMLElement>(".error")?.textContent?.trim();
    if (dialogError) {
      errors.push(`Function declarations validation error: ${dialogError}`);
    }

    const saveBtn = await waitFor(
      () => {
        const btn = dialog.querySelector<HTMLButtonElement>(
          'button[aria-label="Save the current function declarations"]'
        );
        if (
          btn &&
          isVisible(btn) &&
          !btn.disabled &&
          btn.getAttribute("aria-disabled") !== "true"
        ) {
          return btn;
        }
        return null;
      },
      3000,
      50
    );

    if (!saveBtn) {
      errors.push("Save function declarations button not found or stayed disabled.");
      dialog.querySelector<HTMLButtonElement>('button[aria-label="close"]')?.click();
      return;
    }

    saveBtn.click();
    const closed = await waitFor(
      () => (!document.querySelector("ms-edit-function-declarations-dialog") ? true : null),
      3000,
      50
    );
    if (!closed) {
      const postError = dialog.querySelector<HTMLElement>(".error")?.textContent?.trim();
      errors.push(
        postError
          ? `Function declarations dialog stayed open: ${postError}`
          : "Function declarations dialog stayed open after clicking Save."
      );
      dialog.querySelector<HTMLButtonElement>('button[aria-label="close"]')?.click();
    }
    await sleep(200);
  };

  let isApplying = false;

  const applyDefaultsOnNewChat = async (): Promise<void> => {
    if (isApplying) return;
    isApplying = true;
    const errors: string[] = [];

    try {
      const settings = await getSettings();
      const hasSysIndex =
        typeof settings.systemInstructionIndex === "number" &&
        Number.isInteger(settings.systemInstructionIndex) &&
        settings.systemInstructionIndex >= 1;
      const thinkingLevel =
        typeof settings.defaultThinkingLevel === "string"
          ? settings.defaultThinkingLevel.trim()
          : "";
      const enableFunctionCalling = Boolean(settings.enableFunctionCalling);

      if (!hasSysIndex && !thinkingLevel && !enableFunctionCalling) return;

      const { openedPanel } = await ensureRunSettingsOpen(errors);

      if (hasSysIndex && settings.systemInstructionIndex !== null) {
        await selectSystemInstructionByIndex(settings.systemInstructionIndex, errors);
      }

      if (thinkingLevel) {
        await selectThinkingLevel(thinkingLevel, errors);
      }

      if (enableFunctionCalling) {
        await configureFunctionCalling(errors);
      }

      if (openedPanel) {
        document
          .querySelector<HTMLElement>('button[aria-label="Close run settings panel"]')
          ?.click();
      }
    } catch (err) {
      errors.push(`Unexpected error: ${err instanceof Error ? err.message : String(err)}`);
    } finally {
      if (errors.length > 0) {
        console.error("[AIStudio Defaults] Errors:", errors);
      }
      isApplying = false;
    }
  };

  let wasOnNewChat = false;
  const checkRoute = (): void => {
    const isNewChat = location.pathname === "/prompts/new_chat";
    if (isNewChat && !wasOnNewChat) {
      wasOnNewChat = true;
      void applyDefaultsOnNewChat();
    } else if (!isNewChat && wasOnNewChat) {
      wasOnNewChat = false;
    }
  };

  window.addEventListener("popstate", checkRoute);
  setInterval(checkRoute, 400);
  checkRoute();
})();
