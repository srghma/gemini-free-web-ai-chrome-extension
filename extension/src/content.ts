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
  const recordDiagnostic = (type: string, detail: unknown): void => {
    window.dispatchEvent(
      new CustomEvent("bridge_diagnostic", {
        detail: JSON.stringify({ source: "content-script", type, detail }),
      })
    );
  };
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
    if (isNetworkStreaming || turnsHistory.length > 0) {
      stopDomHydration();
      return false;
    }
    const extracted = provider.extractDomTurns();
    if (extracted.t === "error") {
      stopDomHydration();
      reportHydrationError(extracted.error);
      return true;
    }
    const domTurns = extracted.v;
    if (domTurns.length === 0) return false;

    turnsHistory = domTurns;
    stopDomHydration();
    // A delayed DOM snapshot contains old turns. Register them as the server's
    // handled baseline so a historical tool call is never auto-executed again.
    if (!wsClient.sendCurrentSnapshot()) {
      // A closed/connecting socket is transient: on reconnect, the initial data
      // provider sends this now-populated history. Make the deferral observable.
      console.warn(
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
      }, 250);
    });
    hydrationObserver.observe(document.body, { childList: true, subtree: true });
    hydrationTimeout = setTimeout(() => {
      if (turnsHistory.length === 0) {
        const conversationSelectors = [
          "ms-chat-turn",
          "[data-message-author-role]",
          ".qwen-chat-message",
          ".chat-messages-container",
          '[class*="segment-content"]',
          '[class*="message-content"]',
        ];
        const hasVisibleConversationText = conversationSelectors.some((selector) =>
          Array.from(document.querySelectorAll<HTMLElement>(selector)).some((el) => {
            const rect = el.getBoundingClientRect();
            return (rect.width > 0 || rect.height > 0) && Boolean(el.textContent?.trim());
          })
        );
        if (hasVisibleConversationText) {
          reportHydrationError(
            "visible conversation content remained, but the provider extracted no turns before the 20s hydration deadline"
          );
        }
      }
      stopDomHydration();
    }, 20000);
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
      recordDiagnostic("stream_parse_error", {
        provider: provider.id,
        error: msg,
        responseLength: rawResponse.length,
        responseTail: rawResponse.slice(-8000),
      });
      console.error("[Bridge] Stream parse error:", err, { tail: rawResponse.slice(-400) });
      statusBadge.setError(msg);
      sendChatUpdate({ isPrinting: false, isStreaming: false });
      return;
    }

    const domVote = candidates.length === 0 ? (provider.detectPreferenceVote?.() ?? null) : null;
    if (candidates.length === 0 && !domVote) {
      if (provider.isGenerationCancelled?.(rawResponse)) {
        statusBadge.setReady("Generation stopped");
        sendChatUpdate({ isPrinting: false, isStreaming: false });
        return;
      }
      const errMsg = `[Bridge] ${provider.id} parser returned 0 candidates (${rawResponse.length} chars)`;
      recordDiagnostic("stream_no_candidates", {
        provider: provider.id,
        responseLength: rawResponse.length,
        responseTail: rawResponse.slice(-8000),
      });
      console.error(new Error(errMsg), { tail: rawResponse.slice(-400) });
      statusBadge.setError(errMsg);
      sendChatUpdate({ isPrinting: false, isStreaming: false });
      return;
    }

    recordDiagnostic("stream_parse_complete", {
      provider: provider.id,
      candidateCount: candidates.length,
      responseLength: rawResponse.length,
    });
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
      const extracted = provider.extractDomTurns();
      if (extracted.t === "error") {
        reportHydrationError(extracted.error);
      } else if (extracted.v.length > 0) {
        turnsHistory = extracted.v;
      }
    }
    return {
      title: provider.getTitle(),
      turns: turnsHistory,
      prompt: provider.getPromptBoxStatus(isNetworkStreaming),
      preferenceVote: provider.detectPreferenceVote?.() ?? null,
    };
  });

  // DOM history exists independently of the local daemon. Hydrate immediately
  // so a later WebSocket reconnect can send the snapshot instead of starting
  // with an empty tab and waiting for another page mutation.
  startDomHydration();

  statusBadge.onToggle((enabled) => {
    if (enabled) wsClient.enable();
    else wsClient.disable();
  });

  wsClient.onCommand("submit_prompt", async (payload) => {
    const text = typeof payload.text === "string" ? payload.text : "";
    if (text) {
      statusBadge.setWaiting("AI Rendering (Waiting to submit...)");
      const result = await provider.submitPrompt(
        text,
        () => isNetworkStreaming,
        (msg) => {
          statusBadge.setWaiting(msg);
        }
      );
      if (result.t === "error") {
        const msg = `[Bridge] ${provider.displayName} prompt submission failed: ${result.error}`;
        recordDiagnostic("prompt_submission_error", {
          provider: provider.id,
          promptLength: text.length,
          error: result.error,
        });
        console.error(msg);
        statusBadge.setError(msg);
      } else {
        recordDiagnostic("prompt_submission_complete", {
          provider: provider.id,
          promptLength: text.length,
        });
        statusBadge.setReady("Daemon Ready");
      }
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
