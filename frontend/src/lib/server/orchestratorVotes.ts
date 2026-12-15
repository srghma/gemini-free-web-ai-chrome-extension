import { Except_getD } from "../../../../core/types";
import { getCommandParseOptions, parseCommandsFromTurn } from "../../../../shared/commandParser";
import type { PreferenceVoteData } from "../../../../shared/types";
import { triggerDesktopNotification } from "./logger";
import { enqueueBatch } from "./orchestratorQueue";
import { broadcastUiState, sendToExtension } from "./orchestratorTransport";
import { addLog, extractFencedCodeBlocks, normalizeVote } from "./state";
import type { TabSession } from "./types";

export function handlePreferenceVote(
  session: TabSession,
  rawVote: PreferenceVoteData | null | undefined,
): void {
  const vote = normalizeVote(rawVote);
  if (!vote) {
    session.preferenceVote = null;
    session.pendingVariantChoice = null;
    return;
  }

  session.preferenceVote = vote;
  session.pendingVariantChoice = vote;

  const key = `${vote.options.length}_${vote.options[0]?.text.slice(0, 30) ?? ""}`;
  if (session.handledVoteKeys.has(key)) return;

  session.handledVoteKeys.add(key);
  addLog(`A/B Variant Choice Required for [${session.tabId}]! Select in Web UI.`, "warn");
  void triggerDesktopNotification(
    "Gemini Bridge: A/B Choice Required",
    `Select Variant 1 or 2 in Web UI for tab ${session.tabId}`,
  );
}

export function applyUserVariantChoice(session: TabSession, variantIdx: number): void {
  if (!session.pendingVariantChoice) return;
  const chosen = session.pendingVariantChoice.options[variantIdx];
  if (!chosen) return;

  addLog(
    `User selected Variant #${variantIdx + 1} (${chosen.side}) for [${session.tabId}]`,
    "info",
  );

  sendToExtension(session.tabId, {
    command: "select_variant",
    tabId: session.tabId,
    variantIndex: variantIdx,
    selectedText: chosen.text,
  });

  const turnId = `net_turn_${session.turns.length}`;
  const committedTurn = {
    id: turnId,
    type: "ai_chat" as const,
    status: "completed" as const,
    chatContent: chosen.text,
    codeBlocks: extractFencedCodeBlocks(chosen.text),
  };
  session.turns.push(committedTurn);
  session.pendingVariantChoice = null;
  session.preferenceVote = null;

  const cmds = Except_getD(
    parseCommandsFromTurn(committedTurn, getCommandParseOptions(session.provider)),
    [],
  );

  if (cmds.length === 0) {
    session.handledTurnIds.add(turnId);
  } else if (!session.autoExecute) {
    addLog(
      `Auto-execute disabled: ${cmds.length} command(s) in selected variant awaiting manual run for [${session.tabId}]`,
      "warn",
    );
  } else {
    session.handledTurnIds.add(turnId);
    addLog(`Found ${cmds.length} command(s) in selected variant for [${session.tabId}]`, "info");
    enqueueBatch({
      tabId: session.tabId,
      commands: cmds,
      autoSubmit: true,
      action: "execute",
    });
  }

  broadcastUiState();
}
