import type { ChatProvider } from "../providers/types";

const AUTOSCROLL_WRAPPER_ID = "bridge-ext-autoscroll-wrapper";
const AUTOSCROLL_CHECKBOX_ID = "bridge-ext-autoscroll-checkbox";

interface ChromeStorageLocal {
  get(defaults: Record<string, unknown>, cb: (res: Record<string, unknown>) => void): void;
  set(items: Record<string, unknown>): void;
}

interface ChromeGlobal {
  storage?: {
    local?: ChromeStorageLocal;
    onChanged?: {
      addListener(
        cb: (changes: Record<string, { newValue?: unknown }>, areaName: string) => void
      ): void;
    };
  };
}

function getChrome(): ChromeGlobal | undefined {
  return (globalThis as unknown as { chrome?: ChromeGlobal }).chrome;
}

export class AutoScrollManager {
  private enabled = false;
  private timer: ReturnType<typeof setInterval> | null = null;
  private observer: MutationObserver | null = null;

  constructor(private provider: ChatProvider) {
    if (typeof document === "undefined") return;

    const init = (): void => {
      const ch = getChrome();
      if (ch?.storage?.local) {
        ch.storage.local.get({ autoScroll: false }, (res) => {
          this.enabled = Boolean(res.autoScroll);
          this.render();
          if (this.enabled) this.scrollToBottom();
        });

        ch.storage.onChanged?.addListener((changes, areaName) => {
          if (areaName !== "local" || !changes.autoScroll) return;
          this.enabled = Boolean(changes.autoScroll.newValue);
          this.syncCheckbox();
          if (this.enabled) this.scrollToBottom();
        });
      } else {
        this.render();
      }

      this.timer = setInterval(() => this.scrollToBottom(), 5000);

      if (document.body) {
        this.observer = new MutationObserver(() => {
          if (!document.getElementById(AUTOSCROLL_WRAPPER_ID)) {
            this.render();
          }
        });
        this.observer.observe(document.body, { childList: true, subtree: true });
      }
    };

    if (!document.body) {
      document.addEventListener("DOMContentLoaded", init, { once: true });
    } else {
      init();
    }
  }

  public scrollToBottom(): void {
    if (!this.enabled) return;
    for (const el of this.provider.getScrollContainers()) {
      if (el.scrollHeight > el.clientHeight) {
        el.scrollTop = el.scrollHeight;
      }
    }
  }

  private syncCheckbox(): void {
    const cb = document.getElementById(AUTOSCROLL_CHECKBOX_ID) as HTMLInputElement | null;
    if (cb) cb.checked = this.enabled;
  }

  public render(): void {
    if (typeof document === "undefined") return;

    const mount = this.provider.getHeaderMount();
    if (!mount) return;

    let wrapper = document.getElementById(AUTOSCROLL_WRAPPER_ID) as HTMLLabelElement | null;
    if (!wrapper) {
      wrapper = document.createElement("label");
      wrapper.id = AUTOSCROLL_WRAPPER_ID;
      wrapper.title = "Automatically scroll chat to bottom every 5 seconds";
      wrapper.style.cssText =
        "display:inline-flex;align-items:center;gap:5px;margin-right:8px;padding:3px 8px;border-radius:8px;border:1px solid rgba(128,128,128,0.35);font-size:12px;font-family:inherit;font-weight:500;cursor:pointer;user-select:none;color:inherit;pointer-events:auto;";

      const checkbox = document.createElement("input");
      checkbox.type = "checkbox";
      checkbox.id = AUTOSCROLL_CHECKBOX_ID;
      checkbox.style.cssText = "margin:0;cursor:pointer;accent-color:currentColor;";
      checkbox.checked = this.enabled;

      checkbox.addEventListener("change", () => {
        this.enabled = checkbox.checked;
        getChrome()?.storage?.local?.set({ autoScroll: this.enabled });
        if (this.enabled) this.scrollToBottom();
      });

      const labelText = document.createElement("span");
      labelText.textContent = "AutoScroll";

      wrapper.appendChild(checkbox);
      wrapper.appendChild(labelText);

      const badge = document.getElementById("gemini-bridge-status");
      if (mount.floating && badge) {
        badge.appendChild(wrapper);
      } else {
        mount.container.prepend(wrapper);
      }
    } else {
      this.syncCheckbox();
    }
  }

  public destroy(): void {
    if (this.timer) clearInterval(this.timer);
    this.observer?.disconnect();
  }
}
