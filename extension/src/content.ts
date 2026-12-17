import { detectProvider } from "./providers/registry";
import type {
  BridgeGenerationEndDetail,
  BridgeGenerationStartDetail,
  ExtractedTurn,
  PreferenceVoteData,
  ProviderId,
} from "./types";
import { AutoScrollManager } from "./ui/autoScroll";
import { StatusBadgeManager } from "./ui/statusBadge";
import { BridgeWebSocket } from "./ws/client";

interface BridgeGenerationErrorDetail {
  provider?: ProviderId;
  transport?: string;
  url?: string;
  error?: string;
  status?: number;
}

(() => {
  const provider = detectProvider();
  const tabId = `${provider.id}_${Math.random().toString(36).substring(2, 7)}`;
  const statusBadge = new StatusBadgeManager(provider);
  const autoScroll = new AutoScrollManager(provider);
  const wsClient = new BridgeWebSocket(statusBadge, tabId, provider.id);

  let currentModel: string = provider.id;
  let lastNetworkReqPayload: unknown = null;
  let turnsHistory: ExtractedTurn[] = [];
  let isNetworkStreaming = false;
  let lastHref = location.href;
  let hydrationObserver: MutationObserver | null = null;
  let hydrationTimeout: ReturnType<typeof setTimeout> | null = null;
  let hydrationDebounce: ReturnType<typeof setTimeout> | null = null;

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
    if (isNetworkStreaming || turnsHistory.length > 0) {
      stopDomHydration();
      return false;
    }
    const domTurns = provider.extractDomTurns?.() ?? [];
    if (domTurns.length === 0) return false;

    turnsHistory = domTurns;
    stopDomHydration();
    sendChatUpdate({ isPrinting: false });
    return true;
  };

  const startDomHydration = (): void => {
    if (!provider.extractDomTurns) return;
    if (tryHydrateFromDom()) return;
    stopDomHydration();
    if (!document.body) return;

    hydrationObserver = new MutationObserver(() => {
      if (hydrationDebounce) clearTimeout(hydrationDebounce);
      hydrationDebounce = setTimeout(() => {
        tryHydrateFromDom();
      }, 250);
    });
    hydrationObserver.observe(document.body, { childList: true, subtree: true });
    hydrationTimeout = setTimeout(stopDomHydration, 20000);
  };

  const handleRouteChange = (): void => {
    if (location.href === lastHref) return;
    const prevPath = new URL(lastHref).pathname;
    const nextPath = location.pathname;
    lastHref = location.href;

    // If navigating from root "/" into a newly created chat while generating/just-started, keep turnsHistory
    const isNewChatTransition = prevPath === "/" && (isNetworkStreaming || turnsHistory.length > 0);
    if (!isNewChatTransition && !isNetworkStreaming && prevPath !== nextPath) {
      turnsHistory = [];
      sendChatUpdate({ isPrinting: false });
    }
    startDomHydration();
  };

  window.addEventListener("popstate", handleRouteChange);
  window.addEventListener("hashchange", handleRouteChange);
  setInterval(handleRouteChange, 1000);

  const createAiTurn = (
    text: string,
    status: "streaming" | "completed" = "completed"
  ): ExtractedTurn => ({
    id: `net_turn_${turnsHistory.length}`,
    type: "ai_chat",
    status,
    chatContent: text,
    codeBlocks: [],
  });

  const sendChatUpdate = (opts: {
    isPrinting: boolean;
    isStreaming?: boolean;
    turns?: ExtractedTurn[];
    preferenceVote?: PreferenceVoteData | null;
  }): void => {
    const promptStatus = provider.getPromptBoxStatus(isNetworkStreaming);
    wsClient.send({
      event: "tab_chat_update",
      tabId,
      provider: provider.id,
      title: provider.getTitle(),
      isPrinting: opts.isPrinting,
      isNetworkStreaming: opts.isStreaming ?? opts.isPrinting,
      buttonLabel: promptStatus.buttonLabel,
      promptText: promptStatus.promptText,
      turns: opts.turns ?? turnsHistory,
      preferenceVote: opts.preferenceVote ?? null,
    });
  };

  const createPreferenceVote = (candidates: string[]): PreferenceVoteData => ({
    question: "Which response do you prefer?",
    options: candidates.map((text, idx) => ({
      index: idx,
      side: idx === 1 ? ("right" as const) : ("left" as const),
      text,
    })),
    hasSubmitButton: true,
    isSubmitDisabled: false,
  });

  const commitCandidates = (candidates: string[]): PreferenceVoteData | null => {
    if (candidates.length > 1) {
      statusBadge.setReady("⚖️ Preference Vote Pending...");
      return createPreferenceVote(candidates);
    }

    const first = candidates[0];
    if (first) {
      turnsHistory.push(createAiTurn(first, "completed"));
    }

    statusBadge.setReady("Daemon Ready");
    return first ? null : (provider.detectPreferenceVote?.() ?? null);
  };

  window.addEventListener("bridge_generation_start", ((e: Event) => {
    const ce = e as CustomEvent<BridgeGenerationStartDetail>;
    if (!ce.detail) {
      const errMsg = "[Bridge] bridge_generation_start missing event detail";
      console.error(new Error(errMsg));
      statusBadge.setError(errMsg);
      return;
    }
    isNetworkStreaming = true;
    currentModel = ce.detail.model || currentModel;
    lastNetworkReqPayload = ce.detail.payload ?? lastNetworkReqPayload;

    if (lastNetworkReqPayload) {
      const parsedTurns = provider.parseRequestTurns(lastNetworkReqPayload);
      if (provider.id === "aistudio") {
        if (parsedTurns.length > 0) turnsHistory = parsedTurns;
      } else {
        for (const t of parsedTurns) {
          const prev = turnsHistory[turnsHistory.length - 1];
          if (prev && prev.type === "user" && prev.userContent === t.userContent) continue;
          turnsHistory.push({ ...t, id: `net_turn_${turnsHistory.length}` });
        }
      }
    }

    statusBadge.setRunning("AI Generating...");
    sendChatUpdate({ isPrinting: true, isStreaming: true });
    autoScroll.scrollToBottom();
  }) as EventListener);

  window.addEventListener("bridge_generation_end", ((e: Event) => {
    const ce = e as CustomEvent<BridgeGenerationEndDetail>;
    isNetworkStreaming = false;
    if (!ce.detail || typeof ce.detail.fullResponse !== "string") {
      const errMsg = "[Bridge] bridge_generation_end missing fullResponse in event detail";
      console.error(new Error(errMsg), ce.detail);
      statusBadge.setError(errMsg);
      sendChatUpdate({ isPrinting: false, isStreaming: false });
      return;
    }
    currentModel = ce.detail.model || currentModel;
    lastNetworkReqPayload = ce.detail.requestPayload ?? lastNetworkReqPayload;

    const rawResponse = ce.detail.fullResponse;
    let candidates: string[];
    try {
      candidates = provider.parseStreamCandidates(rawResponse);
    } catch (err) {
      const msg = err instanceof Error ? err.message : String(err);
      console.error("[Bridge] Stream parse error:", err, { tail: rawResponse.slice(-400) });
      statusBadge.setError(msg);
      sendChatUpdate({ isPrinting: false, isStreaming: false });
      return;
    }

    const domVote = candidates.length === 0 ? (provider.detectPreferenceVote?.() ?? null) : null;
    if (candidates.length === 0 && !domVote) {
      const errMsg = `[Bridge] ${provider.id} parser returned 0 candidates (${rawResponse.length} chars)`;
      console.error(new Error(errMsg), { tail: rawResponse.slice(-400) });
      statusBadge.setError(errMsg);
      sendChatUpdate({ isPrinting: false, isStreaming: false });
      return;
    }

    const preferenceVote = commitCandidates(candidates);
    const promptStatus = provider.getPromptBoxStatus(false);

    wsClient.send({
      event: "tab_chat_update",
      tabId,
      provider: provider.id,
      title: provider.getTitle(),
      isPrinting: false,
      isNetworkStreaming: false,
      buttonLabel: promptStatus.buttonLabel,
      promptText: promptStatus.promptText,
      turns: turnsHistory,
      preferenceVote,
    });
    autoScroll.scrollToBottom();
  }) as EventListener);

  window.addEventListener("bridge_generation_error", ((e: Event) => {
    const ce = e as CustomEvent<BridgeGenerationErrorDetail>;
    isNetworkStreaming = false;
    if (!ce.detail) {
      const errMsg = "[Bridge] bridge_generation_error missing event detail";
      console.error(new Error(errMsg));
      statusBadge.setError(errMsg);
      sendChatUpdate({ isPrinting: false, isStreaming: false });
      return;
    }
    const msg =
      ce.detail.error || (ce.detail.status ? `HTTP ${ce.detail.status}` : "Generation Error");
    console.error("[Bridge] Generation error:", msg, ce.detail);
    statusBadge.setError(msg);
    sendChatUpdate({ isPrinting: false, isStreaming: false });
  }) as EventListener);

  wsClient.setInitialDataProvider(() => {
    if (turnsHistory.length === 0) {
      const domTurns = provider.extractDomTurns?.() ?? [];
      if (domTurns.length > 0) turnsHistory = domTurns;
    }
    if (turnsHistory.length === 0) {
      setTimeout(startDomHydration, 0);
    }

    return {
      title: provider.getTitle(),
      turns: turnsHistory,
      prompt: provider.getPromptBoxStatus(isNetworkStreaming),
      preferenceVote: provider.detectPreferenceVote?.() ?? null,
    };
  });

  statusBadge.onToggle((enabled) => {
    if (enabled) wsClient.enable();
    else wsClient.disable();
  });

  wsClient.onCommand("submit_prompt", async (payload) => {
    const text = typeof payload.text === "string" ? payload.text : "";
    if (text) {
      statusBadge.setWaiting("AI Rendering (Waiting to submit...)");
      await provider.submitPrompt(
        text,
        () => isNetworkStreaming,
        (msg) => {
          statusBadge.setWaiting(msg);
        }
      );
      statusBadge.setReady("Daemon Ready");
    }
  });

  wsClient.onCommand("select_variant", async (payload) => {
    const idx = typeof payload.variantIndex === "number" ? payload.variantIndex : 0;
    const selectedText = typeof payload.selectedText === "string" ? payload.selectedText : "";

    if (provider.clickVariantChoice) {
      statusBadge.setReady(`Selecting Variant #${idx + 1}...`);
      await provider.clickVariantChoice(idx);
    }

    if (selectedText) {
      turnsHistory.push(createAiTurn(selectedText, "completed"));
    }

    statusBadge.setReady("Daemon Ready");
    sendChatUpdate({ isPrinting: false, preferenceVote: null });
  });

  wsClient.onCommand("trigger_export", () => {
    const exportJson = provider.buildExportJson
      ? provider.buildExportJson(turnsHistory, currentModel, lastNetworkReqPayload)
      : {
          provider: provider.id,
          title: provider.getTitle(),
          model: currentModel,
          turns: turnsHistory,
        };
    wsClient.send({
      event: "export_chat_json",
      tabId,
      exportJson,
    });
  });
})();
