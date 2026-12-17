import type { ChatProvider } from "../providers/types";
import type { BridgeConnectionStatus } from "../types";

const ensureBadgeButton = (
  badge: HTMLElement,
  id: string,
  onClick: (e: MouseEvent) => void
): HTMLButtonElement => {
  let btn = badge.querySelector<HTMLButtonElement>(`#${id}`);
  if (!btn) {
    btn = document.createElement("button");
    btn.id = id;
    btn.style.cssText =
      "margin-left:4px;padding:2px 6px;border-radius:6px;font-size:10px;font-family:inherit;font-weight:700;cursor:pointer;border:1px solid rgba(255,255,255,0.25);background:rgba(255,255,255,0.1);color:inherit;transition:all 0.2s;";
    btn.addEventListener("click", (e) => {
      e.stopPropagation();
      onClick(e);
    });
    badge.appendChild(btn);
  }
  return btn;
};

const BADGE_STYLES: Record<
  BridgeConnectionStatus,
  { bg: string; fg: string; border: string; icon: string }
> = {
  ready: {
    bg: "rgba(46, 125, 50, 0.2)",
    fg: "#81c784",
    border: "rgba(129, 199, 132, 0.35)",
    icon: "🟢",
  },
  running: {
    bg: "rgba(245, 124, 0, 0.2)",
    fg: "#ffb74d",
    border: "rgba(255, 183, 77, 0.35)",
    icon: "🟡",
  },
  waiting: {
    bg: "rgba(33, 150, 243, 0.2)",
    fg: "#64b5f6",
    border: "rgba(100, 181, 246, 0.35)",
    icon: "⏳",
  },
  error: {
    bg: "rgba(211, 47, 47, 0.2)",
    fg: "#e57373",
    border: "rgba(229, 115, 115, 0.35)",
    icon: "🔴",
  },
  offline: {
    bg: "rgba(60, 60, 60, 0.75)",
    fg: "#ccc",
    border: "rgba(120, 120, 120, 0.4)",
    icon: "⚪",
  },
};

export class StatusBadgeManager {
  private state = {
    status: "offline" as BridgeConnectionStatus,
    label: "Connecting...",
  };

  private isUserDisabled = false;
  private onToggleCallback: ((enabled: boolean) => void) | null = null;

  constructor(private provider?: ChatProvider) {
    if (typeof document !== "undefined") {
      const startObserver = (): void => {
        this.render();
        if (!document.body) return;
        const observer = new MutationObserver(() => {
          if (!document.getElementById("gemini-bridge-status")) {
            this.render();
          }
        });
        observer.observe(document.body, { childList: true, subtree: true });
      };

      if (!document.body) {
        document.addEventListener("DOMContentLoaded", startObserver, { once: true });
      } else {
        startObserver();
      }
    }
  }

  public onToggle(cb: (enabled: boolean) => void): void {
    this.onToggleCallback = cb;
  }

  public get isDisabled(): boolean {
    return this.isUserDisabled;
  }

  public setRunning(type: string, _timeout?: string): void {
    if (this.isUserDisabled) return;
    this.state.status = "running";
    this.state.label =
      type.startsWith("Executing") || type.startsWith("AI") || type.startsWith("Submitting")
        ? type
        : `Executing ${type.toUpperCase()}...`;
    this.render();
  }

  public setReady(msg = "Daemon Ready"): void {
    if (this.isUserDisabled) return;
    this.state.status = "ready";
    this.state.label = msg;
    this.render();
  }

  public setWaiting(msg = "Waiting for UI to settle..."): void {
    if (this.isUserDisabled) return;
    this.state.status = "waiting";
    this.state.label = msg;
    this.render();
  }

  public setError(msg = "Bridge Error"): void {
    if (this.isUserDisabled) return;
    this.state.status = "error";
    this.state.label = msg;
    this.render();
  }

  public setOffline(msg = "Daemon Offline"): void {
    if (this.isUserDisabled) return;
    this.state.status = "offline";
    this.state.label = msg;
    this.render();
  }

  public render(): void {
    if (typeof document === "undefined") return;

    const mount = this.provider?.getHeaderMount() ?? null;
    const fallbackContainer =
      document.querySelector<HTMLElement>("ms-header .toolbar-right") ||
      document.querySelector<HTMLElement>("ms-header") ||
      document.querySelector<HTMLElement>("ms-playground-toolbar") ||
      document.body;

    const container = mount?.container ?? fallbackContainer;
    const isFloating =
      mount?.floating ?? !document.querySelector("ms-header, ms-playground-toolbar");
    if (!container) return;

    let badge = document.getElementById("gemini-bridge-status");
    if (!badge) {
      badge = document.createElement("div");
      badge.id = "gemini-bridge-status";
      const floatingCss = isFloating
        ? "position:fixed;top:10px;right:14px;z-index:2147483647;backdrop-filter:blur(8px);"
        : "margin-right:8px;";
      badge.style.cssText = `display:inline-flex;align-items:center;gap:6px;padding:3px 8px;border-radius:12px;font-size:11px;font-family:monospace;font-weight:600;user-select:none;flex-shrink:0;pointer-events:auto;${floatingCss}`;
      container.prepend(badge);
    }

    const style = this.isUserDisabled
      ? BADGE_STYLES.offline
      : BADGE_STYLES[this.state.status] || BADGE_STYLES.offline;
    badge.style.background = style.bg;
    badge.style.color = style.fg;
    badge.style.border = `1px solid ${style.border}`;
    badge.title = this.isUserDisabled ? "Bridge Disabled" : this.state.label;

    let textSpan = badge.querySelector<HTMLSpanElement>("#gemini-bridge-text");
    if (!textSpan) {
      textSpan = document.createElement("span");
      textSpan.id = "gemini-bridge-text";
      badge.appendChild(textSpan);
    }
    const displayLabel = this.isUserDisabled
      ? "Bridge Disabled"
      : this.state.label.length > 90
        ? `${this.state.label.slice(0, 87)}...`
        : this.state.label;
    textSpan.textContent = `${style.icon} ${displayLabel}`;

    const toggleBtn = ensureBadgeButton(badge, "gemini-bridge-toggle-btn", () => {
      this.isUserDisabled = !this.isUserDisabled;
      this.render();
      this.onToggleCallback?.(!this.isUserDisabled);
    });
    toggleBtn.textContent = this.isUserDisabled ? "🔌 Connect" : "✕";
    toggleBtn.title = this.isUserDisabled ? "Reconnect bridge" : "Disconnect bridge";
  }
}
