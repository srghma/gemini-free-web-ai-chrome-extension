import { type BridgeSession, recordDiagnostic } from "./session";
import { reconcileHydratedTurns } from "./turns";

const HYDRATION_DEBOUNCE_MS = 250;
const HYDRATION_TIMEOUT_MS = 20000;
const HYDRATION_RETRY_DELAY_MS = 5000;
const ROUTE_POLL_INTERVAL_MS = 1000;

const CONVERSATION_SELECTORS = [
  "ms-chat-turn",
  "[data-message-author-role]",
  ".qwen-chat-message",
  ".chat-messages-container",
  '[class*="segment-content"]',
  '[class*="message-content"]',
] as const;

const hasVisibleConversationText = (): boolean =>
  CONVERSATION_SELECTORS.some((selector) =>
    Array.from(document.querySelectorAll<HTMLElement>(selector)).some((el) => {
      const rect = el.getBoundingClientRect();
      return (rect.width > 0 || rect.height > 0) && Boolean(el.textContent?.trim());
    })
  );

export interface DomHydrator {
  start: () => void;
  startDomHydration: () => void;
  reportHydrationError: (message: string) => void;
}

export const createDomHydrator = (session: BridgeSession): DomHydrator => {
  const { provider, statusBadge, wsClient } = session;

  let lastHref = location.href;
  let hydrationObserver: MutationObserver | null = null;
  let hydrationTimeout: ReturnType<typeof setTimeout> | null = null;
  let hydrationDebounce: ReturnType<typeof setTimeout> | null = null;
  let hydrationErrorReported = false;

  const reportHydrationError = (message: string): void => {
    if (hydrationErrorReported) return;
    hydrationErrorReported = true;
    const error = new Error(
      `[Bridge] ${provider.displayName} history hydration failed: ${message}`
    );
    console.error(error);
    recordDiagnostic("history_hydration_error", { provider: provider.id, error: message });
    statusBadge.setError(error.message);
  };

  const stopDomHydration = (): void => {
    if (hydrationObserver) {
      hydrationObserver.disconnect();
      hydrationObserver = null;
    }
    if (hydrationTimeout) {
      clearTimeout(hydrationTimeout);
      hydrationTimeout = null;
    }
    if (hydrationDebounce) {
      clearTimeout(hydrationDebounce);
      hydrationDebounce = null;
    }
  };

  const tryHydrateFromDom = (): boolean => {
    if (session.isNetworkStreaming) return false;
    const extracted = provider.extractDomTurns();
    if (extracted.t === "error") {
      stopDomHydration();
      reportHydrationError(extracted.error);
      return true;
    }
    const domTurns = extracted.v;
    if (domTurns.length === 0) return false;

    const merged = reconcileHydratedTurns(domTurns, session.turnsHistory, {
      previousDomIds: session.domTurnIds,
    });
    session.turnsHistory = merged.turns;
    session.domTurnIds = merged.domTurnIds;
    stopDomHydration();
    recordDiagnostic("history_hydration_complete", {
      provider: provider.id,
      domTurnCount: domTurns.length,
      mergedTurnCount: session.turnsHistory.length,
      assistantTurnCount: session.turnsHistory.filter((turn) => turn.type !== "user").length,
    });

    // A delayed DOM snapshot contains old turns. Register them as the server's
    // handled baseline so a historical tool call is never auto-executed again.
    if (!wsClient.sendCurrentSnapshot()) {
      // A closed/connecting socket is transient: on reconnect, the initial data
      // provider sends this now-populated history. Make the deferral observable.
      console.info(
        `[Bridge] ${provider.displayName} history snapshot deferred because the WebSocket is not open; reconnect will send current history`
      );
    }
    return true;
  };

  const startDomHydration = (): void => {
    hydrationErrorReported = false;
    if (tryHydrateFromDom()) return;
    stopDomHydration();
    if (!document.body) return;

    hydrationObserver = new MutationObserver(() => {
      if (hydrationDebounce) clearTimeout(hydrationDebounce);
      hydrationDebounce = setTimeout(() => {
        tryHydrateFromDom();
      }, HYDRATION_DEBOUNCE_MS);
    });
    hydrationObserver.observe(document.body, { childList: true, subtree: true });

    hydrationTimeout = setTimeout(() => {
      if (session.isNetworkStreaming) {
        hydrationTimeout = setTimeout(() => startDomHydration(), HYDRATION_RETRY_DELAY_MS);
        return;
      }
      if (session.turnsHistory.length === 0 && hasVisibleConversationText()) {
        reportHydrationError(
          "visible conversation content remained, but the provider extracted no turns before the 20s hydration deadline"
        );
      }
      stopDomHydration();
    }, HYDRATION_TIMEOUT_MS);
  };

  const handleRouteChange = (): void => {
    if (location.href === lastHref) return;
    const prevPath = new URL(lastHref).pathname;
    const nextPath = location.pathname;
    lastHref = location.href;

    // If navigating from root "/" into a newly created chat while generating/just-started, keep turnsHistory
    const isNewChatTransition =
      prevPath === "/" && (session.isNetworkStreaming || session.turnsHistory.length > 0);
    if (!isNewChatTransition && !session.isNetworkStreaming && prevPath !== nextPath) {
      session.turnsHistory = [];
      session.domTurnIds.clear();
      session.sendChatUpdate({ isPrinting: false });
    }
    startDomHydration();
  };

  const start = (): void => {
    window.addEventListener("popstate", handleRouteChange);
    window.addEventListener("hashchange", handleRouteChange);
    setInterval(handleRouteChange, ROUTE_POLL_INTERVAL_MS);

    // DOM history exists independently of the local daemon. Hydrate immediately
    // so a later WebSocket reconnect can send the snapshot instead of starting
    // with an empty tab and waiting for another page mutation.
    startDomHydration();
  };

  return {
    start,
    startDomHydration,
    reportHydrationError,
  };
};
