import { recordTurnSnapshot } from "../diagnostics";
import type { detectProvider } from "../providers/registry";
import type { ExtractedTurn, PreferenceVoteData } from "../types";
import type { StatusBadgeManager } from "../ui/statusBadge";
import type { BridgeWebSocket } from "../ws/client";
import { ensureUniqueTurnIds } from "./turns";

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
  domTurnIds: Set<string>;
  isNetworkStreaming: boolean;
  sendChatUpdate: (opts: ChatUpdateOptions) => void;
  detectPreferenceVote: () => PreferenceVoteData | null;
  hydrateTurnsIfEmpty: () => string | null;
}

export { recordDiagnostic } from "../diagnostics";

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
    domTurnIds: new Set<string>(),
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
        recordTurnSnapshot("initial_dom_input", extracted.v, { provider: provider.id, tabId });
        session.turnsHistory = ensureUniqueTurnIds(extracted.v);
        session.domTurnIds = new Set(session.turnsHistory.map((turn) => turn.id));
        recordTurnSnapshot("initial_dom_result", session.turnsHistory, {
          provider: provider.id,
          tabId,
        });
      }
      return null;
    },
  };

  return session;
};
