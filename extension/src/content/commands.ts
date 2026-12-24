import type { DomHydrator } from "./hydration";
import { type BridgeSession, recordDiagnostic } from "./session";
import { createAiTurn } from "./turns";

export const registerWsCommands = (session: BridgeSession, hydrator: DomHydrator): void => {
  const { provider, tabId, statusBadge, wsClient } = session;

  wsClient.setInitialDataProvider(() => {
    const hydrationError = session.hydrateTurnsIfEmpty();
    if (hydrationError !== null) {
      hydrator.reportHydrationError(hydrationError);
    }
    return {
      title: provider.getTitle(),
      turns: session.turnsHistory,
      prompt: provider.getPromptBoxStatus(session.isNetworkStreaming),
      preferenceVote: session.detectPreferenceVote(),
    };
  });

  wsClient.onCommand("submit_prompt", async (payload) => {
    const text = typeof payload.text === "string" ? payload.text : "";
    if (!text) return;

    statusBadge.setWaiting("AI Rendering (Waiting to submit...)");
    const result = await provider.submitPrompt(
      text,
      () => session.isNetworkStreaming,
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
  });

  wsClient.onCommand("select_variant", async (payload) => {
    const idx = typeof payload.variantIndex === "number" ? payload.variantIndex : 0;
    const selectedText = typeof payload.selectedText === "string" ? payload.selectedText : "";

    if (provider.variantSelection.kind === "supported") {
      statusBadge.setReady(`Selecting Variant #${idx + 1}...`);
      await provider.variantSelection.click(idx);
    }

    if (selectedText) {
      session.turnsHistory.push(createAiTurn(selectedText, "completed"));
    }

    statusBadge.setReady("Daemon Ready");
    session.sendChatUpdate({ isPrinting: false, preferenceVote: null });
  });

  wsClient.onCommand("trigger_export", () => {
    try {
      // Export should work even when the history observer has not populated its
      // cache yet (for example, immediately after opening a conversation).
      const hydrationError = session.hydrateTurnsIfEmpty();
      if (hydrationError !== null) {
        throw new Error(`Could not extract chat history: ${hydrationError}`);
      }

      const exportJson = provider.buildExportJson(
        session.turnsHistory,
        session.currentModel,
        session.lastNetworkReqPayload
      );
      const sent = wsClient.send({
        event: "export_chat_json",
        tabId,
        exportJson,
      });
      recordDiagnostic("export_chat_json_sent", {
        sent,
        provider: provider.id,
        turnCount: session.turnsHistory.length,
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
};
