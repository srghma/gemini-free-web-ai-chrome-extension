import { setFormControlValue, sleep, waitFor } from "../../utils/dom";

export { sleep, waitFor };

export const setAngularValue = (el: HTMLElement, val: string): void => {
  setFormControlValue(el, val);
  el.dispatchEvent(new KeyboardEvent("keydown", { bubbles: true, key: "Enter", code: "Enter" }));
  el.dispatchEvent(new KeyboardEvent("keyup", { bubbles: true, key: "Enter", code: "Enter" }));
  el.dispatchEvent(new Event("blur", { bubbles: true }));
  el.blur();
};

export const setAngularInputValue = (
  input: HTMLInputElement | HTMLTextAreaElement,
  val: string
): void => {
  input.focus();
  input.select?.();
  let inserted = false;
  try {
    inserted = document.execCommand("insertText", false, val);
  } catch {
    inserted = false;
  }
  if (!inserted || input.value.length === 0) {
    setFormControlValue(input, val);
  } else {
    input.dispatchEvent(new Event("change", { bubbles: true }));
  }
  input.dispatchEvent(new KeyboardEvent("keydown", { bubbles: true, key: "a" }));
  input.dispatchEvent(new KeyboardEvent("keyup", { bubbles: true, key: "a" }));
  input.dispatchEvent(new Event("blur", { bubbles: true }));
  input.blur();
};
