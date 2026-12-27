import { type Except, Except_error } from "@core/types";
import type {
  BridgeGenerationEndDetail,
  BridgeGenerationStartDetail,
  PreferenceVoteData,
  ProviderId,
} from "../types";
import type { AutoScrollManager } from "../ui/autoScroll";
import type { DomHydrator } from "./hydration";
import { type BridgeSession, recordDiagnostic } from "./session";
import { createAiTurn, createPreferenceVote, findLastAiTurn } from "./turns";

interface BridgeGenerationErrorDetail {
  provider?: ProviderId;
  transport?: string;
  url?: string;
  error?: string;
  status?: number;
}

const STREAM_DIAGNOSTIC_TAIL_CHARS = 8000;

export const registerGenerationListeners = (
  session: BridgeSession,
  hydrator: DomHydrator,
  autoScroll: AutoScrollManager
): void => {
  const { provider, statusBadge } = session;

  const commitCandidates = (candidates: string[]): PreferenceVoteData | null => {
    if (candidates.length > 1) {
      statusBadge.setReady("⚖️ Preference Vote Pending...");
      return createPreferenceVote(candidates);
    }

    const first = candidates[0];
    if (first) {
      session.turnsHistory.push(createAiTurn(first, "completed"));
    }

    statusBadge.setReady("Daemon Ready");
    return first ? null : session.detectPreferenceVote();
  };

  const parseStreamCandidatesSafely = (rawResponse: string): Except<string, string[]> => {
    try {
      return provider.parseStreamCandidates(rawResponse);
    } catch (error) {
      // Provider parsers return Except for expected format errors. This last
      // boundary handles programming errors without letting them escape the
      // browser event listener or disappear as an unhandled exception.
      return Except_error(
        error instanceof Error ? error.message : `Unexpected parser exception: ${String(error)}`
      );
    }
  };

  const handleTransientRecovery = (rawResponse: string, candidates: string[]): boolean => {
    const recovery = provider.generation.transientRecovery;
    if (recovery.kind !== "supported" || !recovery.isTransient(rawResponse)) {
      return false;
    }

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
    session.sendChatUpdate({ isPrinting: false });

    void recovery
      .continue(rawResponse, (msg) => statusBadge.setWaiting(msg))
      .then((clicked) => {
        if (clicked) {
          recordDiagnostic("stream_auto_continue_clicked", { provider: provider.id });
          statusBadge.setRunning("Resumed generation...");
        } else {
          recordDiagnostic("stream_auto_continue_missing", { provider: provider.id });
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

    return true;
  };

  const recoverCandidateFromDom = (rawResponse: string): string[] => {
    const domTurns = provider.extractDomTurns();
    if (domTurns.t !== "ok") return [];

    const latestAi = findLastAiTurn(domTurns.v);
    const previousAi = findLastAiTurn(session.turnsHistory);
    if (
      latestAi?.type === "ai_chat" &&
      typeof latestAi.chatContent === "string" &&
      latestAi.chatContent.trim() &&
      latestAi.chatContent !== previousAi?.chatContent
    ) {
      recordDiagnostic("stream_dom_recovered", {
        provider: provider.id,
        responseLength: rawResponse.length,
        recoveredLength: latestAi.chatContent.length,
      });
      console.warn(
        `[Bridge] ${provider.id} stream parser found no text; recovered the response from the page DOM`
      );
      return [latestAi.chatContent];
    }

    return [];
  };

  window.addEventListener("bridge_generation_start", ((e: Event) => {
    const ce = e as CustomEvent<BridgeGenerationStartDetail>;
    if (!ce.detail) {
      const errMsg = "[Bridge] bridge_generation_start missing event detail";
      console.error(new Error(errMsg));
      statusBadge.setError(errMsg);
      return;
    }
    session.isNetworkStreaming = true;
    session.currentModel = ce.detail.model || session.currentModel;
    session.lastNetworkReqPayload = ce.detail.payload ?? session.lastNetworkReqPayload;

    if (session.lastNetworkReqPayload) {
      const parsedTurns = provider.parseRequestTurns(session.lastNetworkReqPayload);
      if (provider.id === "aistudio") {
        if (parsedTurns.length > 0) {
          session.turnsHistory = parsedTurns;
          session.domTurnIds.clear();
        }
      } else {
        for (const t of parsedTurns) {
          const prev = session.turnsHistory[session.turnsHistory.length - 1];
          if (prev && prev.type === "user" && prev.userContent === t.userContent) continue;
          session.turnsHistory.push({ ...t, id: `net_turn_${crypto.randomUUID()}` });
        }
      }
    }

    statusBadge.setRunning("AI Generating...");
    session.sendChatUpdate({ isPrinting: true });
    autoScroll.scrollToBottom();
  }) satisfies EventListener);

  window.addEventListener("bridge_generation_end", ((e: Event) => {
    const ce = e as CustomEvent<BridgeGenerationEndDetail>;
    session.isNetworkStreaming = false;
    hydrator.startDomHydration();

    if (!ce.detail || typeof ce.detail.fullResponse !== "string") {
      const errMsg = "[Bridge] bridge_generation_end missing fullResponse in event detail";
      console.error(new Error(errMsg), ce.detail);
      statusBadge.setError(errMsg);
      session.sendChatUpdate({ isPrinting: false });
      return;
    }

    session.currentModel = ce.detail.model || session.currentModel;
    session.lastNetworkReqPayload = ce.detail.requestPayload ?? session.lastNetworkReqPayload;

    const rawResponse = ce.detail.fullResponse;
    const parsedCandidates = parseStreamCandidatesSafely(rawResponse);
    const parseError = parsedCandidates.t === "error" ? parsedCandidates.error : null;
    if (parseError) {
      recordDiagnostic("stream_parse_error", {
        provider: provider.id,
        error: parseError,
        responseLength: rawResponse.length,
        responseTail: rawResponse.slice(-STREAM_DIAGNOSTIC_TAIL_CHARS),
      });
    }

    let candidates = parsedCandidates.t === "ok" ? parsedCandidates.v : [];
    const domVote = candidates.length === 0 ? session.detectPreferenceVote() : null;

    if (handleTransientRecovery(rawResponse, candidates)) {
      return;
    }

    if (candidates.length === 0 && !domVote) {
      if (provider.generation.isCancelled(rawResponse)) {
        statusBadge.setReady("Generation stopped");
        session.sendChatUpdate({ isPrinting: false });
        return;
      }

      // Some providers change their SSE shape before the DOM changes. Recover
      // the just-rendered assistant turn if it is available and new.
      candidates = recoverCandidateFromDom(rawResponse);

      if (candidates.length === 0) {
        recordDiagnostic("stream_no_candidates", {
          provider: provider.id,
          responseLength: rawResponse.length,
          responseTail: rawResponse.slice(-STREAM_DIAGNOSTIC_TAIL_CHARS),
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
        session.sendChatUpdate({ isPrinting: false });
        return;
      }
    }

    recordDiagnostic("stream_parse_complete", {
      provider: provider.id,
      candidateCount: candidates.length,
      responseLength: rawResponse.length,
    });
    const preferenceVote = commitCandidates(candidates);
    session.sendChatUpdate({ isPrinting: false, preferenceVote });
    autoScroll.scrollToBottom();
  }) satisfies EventListener);

  window.addEventListener("bridge_generation_error", ((e: Event) => {
    const ce = e as CustomEvent<BridgeGenerationErrorDetail>;
    session.isNetworkStreaming = false;
    if (!ce.detail) {
      const errMsg = "[Bridge] bridge_generation_error missing event detail";
      console.error(new Error(errMsg));
      statusBadge.setError(errMsg);
      session.sendChatUpdate({ isPrinting: false });
      return;
    }
    const msg =
      ce.detail.error || (ce.detail.status ? `HTTP ${ce.detail.status}` : "Generation Error");
    console.error("[Bridge] Generation error:", msg, ce.detail);
    statusBadge.setError(msg);
    session.sendChatUpdate({ isPrinting: false });
  }) satisfies EventListener);
};
