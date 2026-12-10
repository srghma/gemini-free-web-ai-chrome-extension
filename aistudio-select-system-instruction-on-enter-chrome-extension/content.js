(() => {
  const DEFAULTS = {
    systemInstructionIndex: null,
    defaultThinkingLevel: "",
  };

  const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms));

  const isVisible = (el) => {
    if (!el) return false;
    const style = getComputedStyle(el);
    if (style.display === "none" || style.visibility === "hidden") return false;
    const rect = el.getBoundingClientRect();
    return rect.width > 0 || rect.height > 0;
  };

  const waitFor = async (predicate, timeout = 7000, step = 50) => {
    const start = Date.now();
    while (Date.now() - start < timeout) {
      const result = predicate();
      if (result) return result;
      await sleep(step);
    }
    return null;
  };

  const waitForEl = (selector, timeout = 7000) =>
    waitFor(() => {
      const el = document.querySelector(selector);
      return el && isVisible(el) ? el : null;
    }, timeout, 50);

  const waitForOverlayClosed = () =>
    waitFor(() => !document.querySelector(".cdk-overlay-pane mat-option"), 2000, 50);

  const closeOverlay = async () => {
    const backdrop = document.querySelector(".cdk-overlay-backdrop");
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

  const closeSystemInstructionsPanel = () => {
    const byLabel = document.querySelector(
      'button[aria-label="Close panel"], button[aria-label="Cerrar panel"]'
    );
    if (byLabel && isVisible(byLabel)) {
      byLabel.click();
      return;
    }
    const icons = Array.from(document.querySelectorAll("button mat-icon"));
    const closeIcon = icons.find(
      (ic) => ic.textContent.trim() === "close" && isVisible(ic.closest("button"))
    );
    closeIcon?.closest("button")?.click();
  };

  const getOptionLabel = (opt) => {
    const primary = opt.querySelector(".mdc-list-item__primary-text");
    return (primary ? primary.textContent : opt.innerText || "").trim();
  };

  const getSettings = () =>
    new Promise((resolve) => {
      chrome.storage.local.get(DEFAULTS, (res) => resolve(res));
    });

  // --- Run Settings Automation on /prompts/new_chat ---
  const ensureRunSettingsOpen = async (errors) => {
    const entry = await waitFor(() => {
      const card = document.querySelector(
        'button[aria-label="System instructions"], .system-instructions-card'
      );
      if (card && isVisible(card)) return { type: "card", el: card };

      const thinking = document.querySelector('mat-select[aria-label="Thinking Level"]');
      if (thinking && isVisible(thinking)) return { type: "thinking", el: thinking };

      const tuneBtn = document.querySelector(
        'button[aria-label="Toggle run settings panel"], .runsettings-toggle-button'
      );
      if (tuneBtn && isVisible(tuneBtn)) return { type: "tuneBtn", el: tuneBtn };

      if (card) return { type: "card", el: card };
      return null;
    }, 7000, 50);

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

  const selectSystemInstructionByIndex = async (index, errors) => {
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

    const presetSelect = await waitFor(() => {
      const selects = Array.from(document.querySelectorAll("mat-select"));
      return selects.find(
        (s) =>
          isVisible(s) &&
          s.getAttribute("aria-label") !== "Thinking Level" &&
          !/^(low|medium|high|extra high)$/i.test(s.innerText.trim()) &&
          !/gemini/i.test(s.innerText)
      );
    }, 4000, 50);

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
    const allOptions = panel ? Array.from(panel.querySelectorAll("mat-option")) : [];
    const instructionOptions = allOptions.filter(
      (opt) => !/create new instruction/i.test(getOptionLabel(opt))
    );

    const zeroBasedIdx = index - 1;
    if (zeroBasedIdx < 0 || zeroBasedIdx >= instructionOptions.length) {
      errors.push(
        `System instruction index ${index} not found (available instructions: ${instructionOptions.length}).`
      );
      await closeOverlay();
    } else {
      instructionOptions[zeroBasedIdx].click();
      await waitForOverlayClosed();
      await sleep(250);
    }

    closeSystemInstructionsPanel();
    await sleep(250);
  };

  const selectThinkingLevel = async (targetLevel, errors) => {
    const thinkingSelect = await waitForEl('mat-select[aria-label="Thinking Level"]', 4000);
    if (!thinkingSelect) {
      errors.push('Thinking Level dropdown (mat-select[aria-label="Thinking Level"]) not found.');
      return;
    }

    const targetNorm = targetLevel.trim().toLowerCase();
    const currentText = thinkingSelect.innerText.trim().toLowerCase();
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
    const options = panel ? Array.from(panel.querySelectorAll("mat-option")) : [];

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

  let isApplying = false;

  const applyDefaultsOnNewChat = async () => {
    if (isApplying) return;
    isApplying = true;
    const errors = [];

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

      if (!hasSysIndex && !thinkingLevel) return;

      const { openedPanel } = await ensureRunSettingsOpen(errors);

      if (hasSysIndex) {
        await selectSystemInstructionByIndex(settings.systemInstructionIndex, errors);
      }

      if (thinkingLevel) {
        await selectThinkingLevel(thinkingLevel, errors);
      }

      if (openedPanel) {
        document.querySelector('button[aria-label="Close run settings panel"]')?.click();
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

  // Detect entering /prompts/new_chat (initial load and Angular SPA transitions)
  let wasOnNewChat = false;
  const checkRoute = () => {
    const isNewChat = location.pathname === "/prompts/new_chat";
    if (isNewChat && !wasOnNewChat) {
      wasOnNewChat = true;
      applyDefaultsOnNewChat();
    } else if (!isNewChat && wasOnNewChat) {
      wasOnNewChat = false;
    }
  };

  window.addEventListener("popstate", checkRoute);
  setInterval(checkRoute, 400);
  checkRoute();
})();
