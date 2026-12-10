import { setFormControlValue, sleep, waitFor } from "../../utils/dom";

export { sleep, waitFor };

export const setAngularValue = (el: HTMLElement, val: string): void => {
  setFormControlValue(el, val);
  el.dispatchEvent(new KeyboardEvent("keydown", { bubbles: true, key: "Enter", code: "Enter" }));
  el.dispatchEvent(new KeyboardEvent("keyup", { bubbles: true, key: "Enter", code: "Enter" }));
  el.dispatchEvent(new Event("blur", { bubbles: true }));
  el.blur();
};
