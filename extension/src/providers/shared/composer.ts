// Shared prompt-box helpers for web-chat providers. Each provider differs only
// in the class/attribute fingerprints it looks for, passed via `ButtonHints`.

import { isVisible } from "../../utils/dom";

export interface ButtonHints {
  /** Class regex identifying a "send/submit" button. */
  sendClassRe: RegExp;
  /** Class tokens that mark a button as disabled (besides the HTML `disabled` attr). */
  extraDisabledClasses: string[];
  /** Icon selector used to detect the "stop generating" control. */
  stopIconSelector: string;
}

export function getComposerControlsRoot(input: HTMLElement): HTMLElement {
  const selector = 'button, div[role="button"]';
  for (
    let ancestor: HTMLElement | null = input;
    ancestor && ancestor !== document.body;
    ancestor = ancestor.parentElement
  ) {
    const controls = Array.from(ancestor.querySelectorAll<HTMLElement>(selector)).filter(isVisible);
    if (controls.length > 0) return ancestor;
  }
  return input;
}

export function getActionButtonsNearInput(input: HTMLElement | null): HTMLElement[] {
  if (!input) return [];
  const root = getComposerControlsRoot(input);
  return Array.from(root.querySelectorAll<HTMLElement>('button, div[role="button"]')).filter(
    isVisible
  );
}

export function isGenerating(input: HTMLElement | null, hints: ButtonHints): boolean {
  const stopIcon = hints.stopIconSelector;
  for (const btn of getActionButtonsNearInput(input)) {
    const aria = (btn.getAttribute("aria-label") || "").toLowerCase();
    const text = (btn.textContent || "").trim().toLowerCase();
    if (aria.includes("stop") || aria.includes("停止") || text === "stop") return true;
    if (btn.querySelector(stopIcon)) return true;
  }
  return false;
}

export function getSendButton(input: HTMLElement | null, hints: ButtonHints): HTMLElement | null {
  const buttons = getActionButtonsNearInput(input);
  for (let i = buttons.length - 1; i >= 0; i -= 1) {
    const btn = buttons[i];
    if (!btn) continue;
    const aria = (btn.getAttribute("aria-label") || "").toLowerCase();
    if (aria.includes("send") || aria.includes("发送")) return btn;
    if (btn.querySelector("svg") && !btn.querySelector("rect")) {
      const cls = btn.className || "";
      if (hints.sendClassRe.test(cls) || btn.getAttribute("role") === "button") return btn;
    }
  }
  return null;
}

export function isButtonDisabled(btn: HTMLElement | null, hints: ButtonHints): boolean {
  if (!btn) return true;
  if (btn instanceof HTMLButtonElement && btn.disabled) return true;
  if (btn.getAttribute("aria-disabled") === "true") return true;
  if (btn.classList.contains("disabled")) return true;
  return (hints.extraDisabledClasses ?? []).some((c) => btn.classList.contains(c));
}
