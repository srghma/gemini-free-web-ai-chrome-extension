import { buildExportJson } from "./dom/jsonExporter";
import { extractCandidatesFromClosureResponse, parseTurnsFromRequest } from "./dom/networkParser";
import { getPromptBoxStatus, submitPrompt } from "./dom/promptBox";
import { clickVariantChoice, detectPreferenceVote } from "./dom/variantDetector";
import type { ExtractedTurn, PreferenceVoteData } from "./types";
import { StatusBadgeManager } from "./ui/statusBadge";
import { BridgeWebSocket } from "./ws/client";

(() => {
  const tabId = `tab_${Math.random().toString(36).substring(2, 7)}`;
  const statusBadge = new StatusBadgeManager();
  const wsClient = new BridgeWebSocket(statusBadge, tabId);

  let currentModel = "models/gemini-3.8-flash";
  let lastNetworkReqPayload: unknown = null;
  let turnsHistory: ExtractedTurn[] = [];

  const createAiTurn = (text: string): ExtractedTurn => ({
    id: `net_turn_${turnsHistory.length}`,
    type: "ai_chat",
    status: "completed",
    chatContent: text,
    codeBlocks: [],
  });

  const sendChatUpdate = (opts: {
    isPrinting: boolean;
    isStreaming?: boolean;
    preferenceVote?: PreferenceVoteData | null;
  }): void => {
    const promptStatus = getPromptBoxStatus();
    wsClient.send({
      event: "tab_chat_update",
      tabId,
      isPrinting: opts.isPrinting,
      isNetworkStreaming: opts.isStreaming ?? opts.isPrinting,
      buttonLabel: promptStatus.buttonLabel,
      promptText: promptStatus.promptText,
      turns: turnsHistory,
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
      turnsHistory.push(createAiTurn(first));
    }

    statusBadge.setReady("Daemon Ready");
    return first ? null : detectPreferenceVote();
  };

  window.addEventListener("gemini_generation_start", ((e: Event) => {
    const ce = e as CustomEvent<{ model?: string; payload?: unknown }>;
    currentModel = ce.detail?.model || currentModel;
    lastNetworkReqPayload = ce.detail?.payload || lastNetworkReqPayload;

    if (lastNetworkReqPayload) {
      const priorTurns = parseTurnsFromRequest(lastNetworkReqPayload);
      if (priorTurns.length > 0) turnsHistory = priorTurns;
    }

    statusBadge.setRunning("AI Generating...");
    sendChatUpdate({ isPrinting: true, isStreaming: true });
  }) as EventListener);

  window.addEventListener("gemini_generation_end", ((e: Event) => {
    const ce = e as CustomEvent<{
      model?: string;
      fullResponse?: string;
      requestPayload?: unknown;
    }>;
    currentModel = ce.detail?.model || currentModel;
    lastNetworkReqPayload = ce.detail?.requestPayload || lastNetworkReqPayload;

    const rawResponse = ce.detail?.fullResponse || "";
    const candidates = extractCandidatesFromClosureResponse(rawResponse);
    const preferenceVote = commitCandidates(candidates);
    const promptStatus = getPromptBoxStatus();

    wsClient.send({
      event: "tab_chat_update",
      tabId,
      isPrinting: false,
      isNetworkStreaming: false,
      buttonLabel: promptStatus.buttonLabel,
      promptText: promptStatus.promptText,
      turns: turnsHistory,
      preferenceVote,
    });
  }) as EventListener);

  window.addEventListener("gemini_generation_error", () => {
    statusBadge.setReady("Generation Error");
    sendChatUpdate({ isPrinting: false, isStreaming: false });
  });

  wsClient.setInitialDataProvider(() => ({
    turns: turnsHistory,
    prompt: getPromptBoxStatus(),
    preferenceVote: detectPreferenceVote(),
  }));

  statusBadge.onToggle((enabled) => {
    if (enabled) wsClient.enable();
    else wsClient.disable();
  });

  wsClient.onCommand("submit_prompt", async (payload) => {
    const text = typeof payload.text === "string" ? payload.text : "";
    if (text) {
      statusBadge.setWaiting("AI Rendering (Waiting to submit...)");
      await submitPrompt(text, (msg) => {
        statusBadge.setWaiting(msg);
      });
      statusBadge.setReady("Daemon Ready");
    }
  });

  wsClient.onCommand("select_variant", async (payload) => {
    const idx = typeof payload.variantIndex === "number" ? payload.variantIndex : 0;
    const selectedText = typeof payload.selectedText === "string" ? payload.selectedText : "";

    statusBadge.setReady(`Selecting Variant #${idx + 1}...`);
    await clickVariantChoice(idx);

    if (selectedText) {
      turnsHistory.push(createAiTurn(selectedText));
    }

    statusBadge.setReady("Daemon Ready");
    sendChatUpdate({ isPrinting: false, preferenceVote: null });
  });

  wsClient.onCommand("trigger_export", () => {
    const exportJson = buildExportJson(turnsHistory, currentModel, lastNetworkReqPayload);
    wsClient.send({
      event: "export_chat_json",
      tabId,
      exportJson,
    });
  });
})();
