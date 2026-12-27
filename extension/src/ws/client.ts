import type { ExtensionWsIn } from "../../../shared/extension/envelope/in";
import type { SelectVariantOut } from "../../../shared/extension/select_variant/out";
import type { StatusRunningOut } from "../../../shared/extension/status_running/out";
import type { SubmitPromptOut } from "../../../shared/extension/submit_prompt/out";
import type { TriggerExportOut } from "../../../shared/extension/trigger_export/out";
import { CONFIG } from "../config";
import { recordTurnSnapshot } from "../diagnostics";
import type { ExtractedTurn, PreferenceVoteData, PromptBoxStatus, ProviderId } from "../types";
import type { StatusBadgeManager } from "../ui/statusBadge";

export type ExtensionWsOut =
  StatusRunningOut | SubmitPromptOut | SelectVariantOut | TriggerExportOut;

export interface InitialDataPayload {
  title: string;
  turns: ExtractedTurn[];
  prompt: PromptBoxStatus;
  preferenceVote: PreferenceVoteData | null;
}

export type CommandHandler = (payload: Record<string, unknown>) => void | Promise<void>;

export class BridgeWebSocket {
  private socket: WebSocket | null = null;
  private isReconnecting = false;
  private retryDelayMs = 2000;
  private isManuallyDisabled = false;
  private commandHandlers = new Map<string, CommandHandler>();
  private initialDataProvider: (() => InitialDataPayload) | null = null;
  private connectionAttempt = 0;

  private recordDiagnostic(type: string, detail: unknown): void {
    window.dispatchEvent(
      new CustomEvent("bridge_diagnostic", {
        detail: JSON.stringify({ source: "ws-client", type, detail }),
      })
    );
  }

  constructor(
    private statusBadge: StatusBadgeManager,
    private tabId: string,
    private providerId: ProviderId = "aistudio"
  ) {
    if (typeof window !== "undefined") {
      window.addEventListener("pagehide", () => {
        if (this.socket && this.socket.readyState === WebSocket.OPEN) {
          try {
            this.send({ event: "tab_disconnected", tabId: this.tabId });
            this.socket.close(1000, "Page closed");
          } catch {}
        }
      });
    }
    this.connect();
  }

  public setInitialDataProvider(provider: () => InitialDataPayload): void {
    this.initialDataProvider = provider;
  }

  /** Refresh the server's existing-turn baseline after late DOM hydration. */
  public sendCurrentSnapshot(): boolean {
    if (!this.initialDataProvider) {
      throw new Error("[Bridge] initialDataProvider must be set before sending a tab snapshot");
    }
    const initData = this.initialDataProvider();
    const sent = this.send({
      event: "tab_connected",
      tabId: this.tabId,
      provider: this.providerId,
      title: initData.title,
      turns: initData.turns,
      promptText: initData.prompt.promptText,
      buttonLabel: initData.prompt.buttonLabel,
      preferenceVote: initData.preferenceVote,
    });
    this.recordDiagnostic("tab_snapshot_sent", {
      sent,
      provider: this.providerId,
      turnCount: initData.turns.length,
      userTurnCount: initData.turns.filter((turn) => turn.type === "user").length,
      assistantTurnCount: initData.turns.filter((turn) => turn.type !== "user").length,
    });
    return sent;
  }

  public onCommand(command: string, handler: CommandHandler): void {
    this.commandHandlers.set(command, handler);
  }

  public disable(): void {
    this.isManuallyDisabled = true;
    if (this.socket) {
      try {
        this.send({ event: "tab_disconnected", tabId: this.tabId });
        this.socket.close(1000, "User disabled tab");
      } catch {}
      this.socket = null;
    }
  }

  public enable(): void {
    this.isManuallyDisabled = false;
    this.connect();
  }

  private connect(): void {
    if (this.isManuallyDisabled) return;
    this.connectionAttempt += 1;
    const attempt = this.connectionAttempt;

    try {
      this.socket = new WebSocket(CONFIG.wsUrl);
    } catch (error) {
      this.recordDiagnostic("websocket_constructor_error", {
        attempt,
        url: CONFIG.wsUrl,
        error: String(error),
      });
      this.statusBadge.setOffline("Daemon Offline");
      this.scheduleReconnect();
      return;
    }

    this.socket.onopen = () => {
      this.recordDiagnostic("websocket_open", { attempt, url: CONFIG.wsUrl });
      if (this.isManuallyDisabled) {
        this.socket?.close();
        return;
      }

      this.isReconnecting = false;
      this.retryDelayMs = 2000;
      this.statusBadge.setReady("Daemon Ready");

      if (!this.sendCurrentSnapshot()) {
        throw new Error("[Bridge] failed to send initial tab snapshot after WebSocket connected");
      }
    };

    this.socket.onmessage = async (event: MessageEvent) => {
      try {
        const data = JSON.parse(event.data) as ExtensionWsOut;

        if ("status" in data && data.status === "running") {
          window.dispatchEvent(
            new CustomEvent("bridge_diagnostic", {
              detail: JSON.stringify({ source: "daemon", type: "status", detail: data }),
            })
          );
          this.statusBadge.setRunning(data.type, String(data.timeout));
          return;
        }

        if ("command" in data) {
          window.dispatchEvent(
            new CustomEvent("bridge_diagnostic", {
              detail: JSON.stringify({ source: "daemon", type: "command_received", detail: data }),
            })
          );
          const handler = this.commandHandlers.get(data.command);
          if (!handler) {
            console.error(`[Bridge] Unhandled daemon command: ${data.command}`, data);
            return;
          }
          await handler(data as unknown as Record<string, unknown>);
        }
      } catch (err) {
        console.error("[Bridge] Failed parsing daemon message:", err);
      }
    };

    this.socket.onclose = (event: CloseEvent) => {
      this.recordDiagnostic("websocket_close", {
        attempt,
        code: event.code,
        reason: event.reason,
        wasClean: event.wasClean,
      });
      if (!this.isManuallyDisabled) {
        this.statusBadge.setOffline("Daemon Offline");
        this.scheduleReconnect();
      }
    };

    this.socket.onerror = (event: Event) => {
      this.recordDiagnostic("websocket_error", { attempt, type: event.type, url: CONFIG.wsUrl });
      this.socket?.close();
    };
  }

  private scheduleReconnect(): void {
    if (this.isReconnecting || this.isManuallyDisabled) return;
    this.recordDiagnostic("websocket_reconnect_scheduled", { delayMs: this.retryDelayMs });
    this.isReconnecting = true;
    setTimeout(() => {
      this.isReconnecting = false;
      this.connect();
    }, this.retryDelayMs);
    this.retryDelayMs = Math.min(this.retryDelayMs * 2, 15000);
  }

  public send(payload: ExtensionWsIn): boolean {
    if (this.socket && this.socket.readyState === WebSocket.OPEN) {
      if ("turns" in payload && Array.isArray(payload.turns)) {
        recordTurnSnapshot(`ws_${payload.event}`, payload.turns, {
          tabId: payload.tabId,
          provider: "provider" in payload ? payload.provider : undefined,
        });
      }
      this.socket.send(JSON.stringify(payload));
      return true;
    }
    return false;
  }
}
