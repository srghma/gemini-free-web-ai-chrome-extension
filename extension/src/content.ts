import { type Except, Except_error } from "@core/types";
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

  const turnText = (turn: ExtractedTurn): string =>
    [turn.userContent, turn.thinkingContent, turn.chatContent]
      .filter((text): text is string => typeof text === "string" && text.trim().length > 0)
      .join("\n")
      .trim()
      .replace(/\s+/g, " ");

  const turnKey = (turn: ExtractedTurn): string => `${turn.type}\u0000${turnText(turn)}`;

  const mergeHydratedTurns = (
    domTurns: readonly ExtractedTurn[],
    networkTurns: readonly ExtractedTurn[]
  ): ExtractedTurn[] => {
    const initialCounts = domTurns.reduce<Readonly<Record<string, number>>>((counts, turn) => {
      const key = turnKey(turn);
      return { ...counts, [key]: (counts[key] ?? 0) + 1 };
    }, {});

    const { kept } = networkTurns.reduce(
      (state, turn) => {
        if (state.seenIds.has(turn.id)) return state;
        const key = turnKey(turn);
        const duplicateCount = state.remaining[key] ?? 0;
        if (duplicateCount > 0) {
          return {
            ...state,
            remaining: { ...state.remaining, [key]: duplicateCount - 1 },
          };
        }
        return {
          kept: [...state.kept, turn],
          seenIds: new Set([...state.seenIds, turn.id]),
          remaining: state.remaining,
        };
      },
      {
        kept: [] as readonly ExtractedTurn[],
        seenIds: new Set<string>(domTurns.map((turn) => turn.id)) as ReadonlySet<string>,
        remaining: initialCounts,
      }
    );

    return [...domTurns, ...kept];
  };

  const tryHydrateFromDom = (): boolean => {
    if (isNetworkStreaming) return false;
    const extracted = provider.extractDomTurns();
    if (extracted.t === "error") {
      stopDomHydration();
      reportHydrationError(extracted.error);
      return true;
    }
    const domTurns = extracted.v;
    if (domTurns.length === 0) return false;

    turnsHistory = mergeHydratedTurns(domTurns, turnsHistory);
    stopDomHydration();
    recordDiagnostic("history_hydration_complete", {
      provider: provider.id,
      domTurnCount: domTurns.length,
      mergedTurnCount: turnsHistory.length,
      assistantTurnCount: turnsHistory.filter((turn) => turn.type !== "user").length,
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
      }, 250);
    });
    hydrationObserver.observe(document.body, { childList: true, subtree: true });
    hydrationTimeout = setTimeout(() => {
      if (isNetworkStreaming) {
        hydrationTimeout = setTimeout(() => startDomHydration(), 5000);
        return;
      }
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
    id: `local_ai_${crypto.randomUUID()}`,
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
    return first ? null : detectPreferenceVote();
  };

  const detectPreferenceVote = (): PreferenceVoteData | null =>
    provider.preferenceVote.kind === "supported" ? provider.preferenceVote.detect() : null;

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
          turnsHistory.push({ ...t, id: `net_turn_${crypto.randomUUID()}` });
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
    startDomHydration();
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
    let parsedCandidates: Except<string, string[]>;
    try {
      parsedCandidates = provider.parseStreamCandidates(rawResponse);
    } catch (error) {
      // Provider parsers return Except for expected format errors. This last
      // boundary handles programming errors without letting them escape the
      // browser event listener or disappear as an unhandled exception.
      parsedCandidates = Except_error(
        error instanceof Error ? error.message : `Unexpected parser exception: ${String(error)}`
      );
    }
    const parseError = parsedCandidates.t === "error" ? parsedCandidates.error : null;
    if (parseError) {
      recordDiagnostic("stream_parse_error", {
        provider: provider.id,
        error: parseError,
        responseLength: rawResponse.length,
        responseTail: rawResponse.slice(-8000),
      });
    }
    let candidates = parsedCandidates.t === "ok" ? parsedCandidates.v : [];

    const domVote = candidates.length === 0 ? detectPreferenceVote() : null;
    const recovery = provider.generation.transientRecovery;
    if (recovery.kind === "supported" && recovery.isTransient(rawResponse)) {
      // Handle recoverable provider errors before the no-candidates check:
      // a transient failure can arrive after the model emitted thinking text.
      recordDiagnostic("stream_transient_error", {
        provider: provider.id,
        responseLength: rawResponse.length,
        candidateCount: candidates.length,
      });
      // Preserve any partial answer (including DeepSeek's thinking-only
      // fallback) before attempting to resume the provider generation.
      if (candidates.length > 0) commitCandidates(candidates);
      statusBadge.setWaiting("Transient error; will click Continue...");
      sendChatUpdate({ isPrinting: false, isStreaming: false });
      void recovery
        .continue(rawResponse, (msg) => statusBadge.setWaiting(msg))
        .then((clicked) => {
          if (clicked) {
            recordDiagnostic("stream_auto_continue_clicked", {
              provider: provider.id,
            });
            statusBadge.setRunning("Resumed generation...");
          } else {
            recordDiagnostic("stream_auto_continue_missing", {
              provider: provider.id,
            });
            console.warn(
              `[Bridge] ${provider.id} transient error ended without a visible Continue button`
            );
            statusBadge.setWaiting("Generation paused; Continue button was not available");
          }
        })
        .catch((err: unknown) => {
          const message = err instanceof Error ? err.message : String(err);
          recordDiagnostic("stream_auto_continue_failed", {
            provider: provider.id,
            error: message,
          });
          console.error(`[Bridge] ${provider.id} Continue action failed: ${message}`);
          statusBadge.setError(`${provider.displayName} Continue action failed`);
        });
      return;
    }

    if (candidates.length === 0 && !domVote) {
      if (provider.generation.isCancelled(rawResponse)) {
        statusBadge.setReady("Generation stopped");
        sendChatUpdate({ isPrinting: false, isStreaming: false });
        return;
      }
      // Some providers change their SSE shape before the DOM changes. Recover
      // the just-rendered assistant turn if it is available and new.
      const domTurns = provider.extractDomTurns();
      if (domTurns.t === "ok") {
        const latestAi = [...domTurns.v].reverse().find((turn) => turn.type === "ai_chat");
        const previousAi = [...turnsHistory].reverse().find((turn) => turn.type === "ai_chat");
        if (
          latestAi?.type === "ai_chat" &&
          typeof latestAi.chatContent === "string" &&
          latestAi.chatContent.trim() &&
          latestAi.chatContent !== previousAi?.chatContent
        ) {
          candidates = [latestAi.chatContent];
          recordDiagnostic("stream_dom_recovered", {
            provider: provider.id,
            responseLength: rawResponse.length,
            recoveredLength: latestAi.chatContent.length,
          });
          console.warn(
            `[Bridge] ${provider.id} stream parser found no text; recovered the response from the page DOM`
          );
        }
      }
      if (candidates.length === 0) {
        recordDiagnostic("stream_no_candidates", {
          provider: provider.id,
          responseLength: rawResponse.length,
          responseTail: rawResponse.slice(-8000),
        });
        if (parseError) {
          console.error(
            `[Bridge] Stream parse failed and DOM recovery found no response: ${parseError}`
          );
          statusBadge.setError(parseError);
        } else {
          console.warn(
            `[Bridge] ${provider.id} stream contained no response text (${rawResponse.length} chars)`
          );
          statusBadge.setWaiting("No response text captured; check the provider page");
        }
        sendChatUpdate({ isPrinting: false, isStreaming: false });
        return;
      }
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
      preferenceVote: detectPreferenceVote(),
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
        if (msg.includes("composer did not become ready")) {
          console.warn(
            `[Bridge] ${provider.displayName} prompt submission is still blocked: ${result.error}`
          );
          statusBadge.setWaiting("Prompt not sent; waiting for the current response to finish");
        } else {
          console.error(msg);
          statusBadge.setError(msg);
        }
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

    if (provider.variantSelection.kind === "supported") {
      statusBadge.setReady(`Selecting Variant #${idx + 1}...`);
      await provider.variantSelection.click(idx);
    }

    if (selectedText) {
      turnsHistory.push(createAiTurn(selectedText, "completed"));
    }

    statusBadge.setReady("Daemon Ready");
    sendChatUpdate({ isPrinting: false, preferenceVote: null });
  });

  wsClient.onCommand("trigger_export", () => {
    try {
      // Export should work even when the history observer has not populated its
      // cache yet (for example, immediately after opening a conversation).
      if (turnsHistory.length === 0) {
        const extracted = provider.extractDomTurns();
        if (extracted.t === "error") {
          throw new Error(`Could not extract chat history: ${extracted.error}`);
        }
        turnsHistory = extracted.v;
      }

      const exportJson = provider.buildExportJson(turnsHistory, currentModel, lastNetworkReqPayload);
      const sent = wsClient.send({
        event: "export_chat_json",
        tabId,
        exportJson,
      });
      recordDiagnostic("export_chat_json_sent", {
        sent,
        provider: provider.id,
        turnCount: turnsHistory.length,
      });
      if (!sent) {
        throw new Error("Export could not be sent: extension WebSocket is not connected");
      }
      statusBadge.setReady("Chat export sent to daemon");
    } catch (err) {
      const message = err instanceof Error ? err.message : String(err);
      console.error("[Bridge] Chat export failed:", err);
      recordDiagnostic("export_chat_json_failed", { provider: provider.id, error: message });
      statusBadge.setError(`Export failed: ${message}`);
    }
  });
})();
