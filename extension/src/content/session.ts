import type { detectProvider } from "../providers/registry";
import type { ExtractedTurn, PreferenceVoteData } from "../types";
import type { StatusBadgeManager } from "../ui/statusBadge";
import type { BridgeWebSocket } from "../ws/client";

export type ProviderAdapter = ReturnType<typeof detectProvider>;

export interface ChatUpdateOptions {
  isPrinting: boolean;
  turns?: ExtractedTurn[];
  preferenceVote?: PreferenceVoteData | null;
}

export interface BridgeSession {
  readonly provider: ProviderAdapter;
  readonly tabId: string;
  readonly statusBadge: StatusBadgeManager;
  readonly wsClient: BridgeWebSocket;
  currentModel: string;
  lastNetworkReqPayload: unknown;
  turnsHistory: ExtractedTurn[];
  isNetworkStreaming: boolean;
  sendChatUpdate: (opts: ChatUpdateOptions) => void;
  detectPreferenceVote: () => PreferenceVoteData | null;
  hydrateTurnsIfEmpty: () => string | null;
}

export const recordDiagnostic = (type: string, detail: unknown): void => {
  window.dispatchEvent(
    new CustomEvent("bridge_diagnostic", {
      detail: JSON.stringify({ source: "content-script", type, detail }),
    })
  );
};

export const createBridgeSession = (deps: {
  provider: ProviderAdapter;
  tabId: string;
  statusBadge: StatusBadgeManager;
  wsClient: BridgeWebSocket;
}): BridgeSession => {
  const { provider, tabId, statusBadge, wsClient } = deps;

  const session: BridgeSession = {
    provider,
    tabId,
    statusBadge,
    wsClient,
    currentModel: provider.id,
    lastNetworkReqPayload: null,
    turnsHistory: [],
    isNetworkStreaming: false,

    sendChatUpdate: (opts) => {
      const promptStatus = provider.getPromptBoxStatus(session.isNetworkStreaming);
      wsClient.send({
        event: "tab_chat_update",
        tabId,
        provider: provider.id,
        title: provider.getTitle(),
        isPrinting: opts.isPrinting,
        isNetworkStreaming: opts.isPrinting,
        buttonLabel: promptStatus.buttonLabel,
        promptText: promptStatus.promptText,
        turns: opts.turns ?? session.turnsHistory,
        preferenceVote: opts.preferenceVote ?? null,
      });
    },

    detectPreferenceVote: () =>
      provider.preferenceVote.kind === "supported" ? provider.preferenceVote.detect() : null,

    hydrateTurnsIfEmpty: () => {
      if (session.turnsHistory.length > 0) return null;
      const extracted = provider.extractDomTurns();
      if (extracted.t === "error") return extracted.error;
      if (extracted.v.length > 0) {
        session.turnsHistory = extracted.v;
      }
      return null;
    },
  };

  return session;
};
