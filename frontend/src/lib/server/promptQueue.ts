import { assertNever } from "../../../../core/asserts";
import { Except_getD } from "../../../../core/types";
import {
  getCommandParseOptions,
  parseAutoExecCommandsFromTurn,
} from "../../../../shared/commandParser";
import type { PromptQueueConfig, QueuedPromptItem } from "../../../../shared/types";
import { executionQueue } from "./orchestratorQueueState";
import { broadcastUiState, sendToExtension } from "./orchestratorTransport";
import { loadSettings } from "./settings";
import { addLog, bridgeState } from "./state";
import type { TabSession } from "./types";

const drainTimers = new Map<string, ReturnType<typeof setTimeout>>();

export type DrainDecision =
  | { t: "skip" }
  | { t: "send_single"; item: QueuedPromptItem }
  | { t: "send_combined"; items: readonly QueuedPromptItem[]; combinedText: string };

export function hasActiveOrQueuedCommandBatch(tabId: string): boolean {
  if (bridgeState.currentTask?.tabId === tabId) return true;
  return executionQueue.some((batch) => batch.tabId === tabId);
}

export function latestTurnHasCommands(session: Pick<TabSession, "turns" | "provider">): boolean {
  const latest = session.turns[session.turns.length - 1];
  if (!latest || latest.type === "user") return false;
  const cmds = Except_getD(
    parseAutoExecCommandsFromTurn(latest, getCommandParseOptions(session.provider)),
    [],
  );
  return cmds.length > 0;
}

export function decideQueueDrain(
  session: Pick<
    TabSession,
    | "promptQueue"
    | "isPrinting"
    | "pendingVariantChoice"
    | "lastCommandFailed"
    | "turns"
    | "provider"
  >,
  cfg: PromptQueueConfig,
  hasActiveBatch: boolean,
): DrainDecision {
  if (session.promptQueue.length === 0) return { t: "skip" };
  if (!cfg.autoSend) return { t: "skip" };
  if (session.isPrinting) return { t: "skip" };
  if (session.pendingVariantChoice) return { t: "skip" };
  if (hasActiveBatch) return { t: "skip" };
  if (cfg.onlyIfNoCommands && latestTurnHasCommands(session)) return { t: "skip" };
  if (cfg.pauseOnError && session.lastCommandFailed) return { t: "skip" };

  if (cfg.combineAll) {
    const items = [...session.promptQueue];
    return {
      t: "send_combined",
      items,
      combinedText: items.map((item) => item.text).join("\n\n"),
    };
  }
  const first = session.promptQueue[0];
  return first ? { t: "send_single", item: first } : { t: "skip" };
}

export function canDrainPromptQueue(session: TabSession): boolean {
  return (
    decideQueueDrain(
      session,
      loadSettings().promptQueue,
      hasActiveOrQueuedCommandBatch(session.tabId),
    ).t !== "skip"
  );
}

export function cancelPromptQueueTimer(tabId: string): void {
  const existing = drainTimers.get(tabId);
  if (existing !== undefined) {
    clearTimeout(existing);
    drainTimers.delete(tabId);
  }
}

function dispatchQueuedText(session: TabSession, text: string): boolean {
  const sent = sendToExtension(session.tabId, {
    command: "submit_prompt",
    tabId: session.tabId,
    text,
  });
  if (sent) {
    session.lastCommandFailed = false;
  }
  return sent;
}

function drainPromptQueueNow(tabId: string): void {
  drainTimers.delete(tabId);
  const session = bridgeState.tabs.get(tabId);
  if (!session) return;

  const decision = decideQueueDrain(
    session,
    loadSettings().promptQueue,
    hasActiveOrQueuedCommandBatch(session.tabId),
  );

  switch (decision.t) {
    case "skip":
      return;
    case "send_combined": {
      const items = session.promptQueue.splice(0, decision.items.length);
      if (items.length === 0) return;
      if (dispatchQueuedText(session, decision.combinedText)) {
        addLog(
          `Auto-sent ${items.length} combined queued prompt(s) to [${session.tabId}]`,
          "success",
        );
      } else {
        session.promptQueue.unshift(...items);
        addLog(`Failed to auto-send queued prompt(s) to [${session.tabId}]`, "warn");
      }
      break;
    }
    case "send_single": {
      const next = session.promptQueue.shift();
      if (!next) return;
      if (dispatchQueuedText(session, next.text)) {
        addLog(`Auto-sent queued prompt to [${session.tabId}]`, "success");
      } else {
        session.promptQueue.unshift(next);
        addLog(`Failed to auto-send queued prompt to [${session.tabId}]`, "warn");
      }
      break;
    }
    default:
      return assertNever(decision);
  }
  broadcastUiState();
}

export function schedulePromptQueueDrain(
  session: TabSession,
  opts?: { reschedule?: boolean },
): void {
  if (!canDrainPromptQueue(session)) {
    cancelPromptQueueTimer(session.tabId);
    return;
  }

  if (opts?.reschedule) {
    cancelPromptQueueTimer(session.tabId);
  } else if (drainTimers.has(session.tabId)) {
    return;
  }

  const delayMs = loadSettings().promptQueue.delayMs;
  const timer = setTimeout(() => {
    drainPromptQueueNow(session.tabId);
  }, delayMs);
  drainTimers.set(session.tabId, timer);
}

export function enqueuePrompt(session: TabSession, text: string): QueuedPromptItem | null {
  const trimmed = text.trim();
  if (!trimmed) return null;
  const item: QueuedPromptItem = {
    id: crypto.randomUUID(),
    text: trimmed,
    createdAt: new Date().toISOString().slice(0, 19),
  };
  session.promptQueue.push(item);
  addLog(`Queued prompt #${session.promptQueue.length} for [${session.tabId}]`, "info");
  schedulePromptQueueDrain(session);
  return item;
}

export function removeQueuedPrompt(session: TabSession, itemId: string): boolean {
  const idx = session.promptQueue.findIndex((item) => item.id === itemId);
  if (idx === -1) return false;
  session.promptQueue.splice(idx, 1);
  if (session.promptQueue.length === 0) {
    cancelPromptQueueTimer(session.tabId);
  }
  addLog(`Removed queued prompt from [${session.tabId}]`, "info");
  return true;
}

export function updateQueuedPrompt(session: TabSession, itemId: string, text: string): boolean {
  const trimmed = text.trim();
  if (!trimmed) return false;
  const item = session.promptQueue.find((entry) => entry.id === itemId);
  if (!item) return false;
  item.text = trimmed;
  addLog(`Updated queued prompt in [${session.tabId}]`, "info");
  return true;
}

export function clearPromptQueue(session: TabSession): number {
  const count = session.promptQueue.length;
  if (count === 0) return 0;
  session.promptQueue = [];
  cancelPromptQueueTimer(session.tabId);
  addLog(`Cleared ${count} queued prompt(s) for [${session.tabId}]`, "info");
  return count;
}

export function moveQueuedPrompt(
  session: TabSession,
  itemId: string,
  direction: "up" | "down",
): boolean {
  const idx = session.promptQueue.findIndex((item) => item.id === itemId);
  if (idx === -1) return false;
  const targetIdx = direction === "up" ? idx - 1 : idx + 1;
  if (targetIdx < 0 || targetIdx >= session.promptQueue.length) return false;
  const [item] = session.promptQueue.splice(idx, 1);
  if (!item) return false;
  session.promptQueue.splice(targetIdx, 0, item);
  return true;
}

export function sendQueuedPromptNow(session: TabSession, itemId?: string): boolean {
  if (session.promptQueue.length === 0) return false;
  const idx = itemId ? session.promptQueue.findIndex((item) => item.id === itemId) : 0;
  if (idx === -1) return false;
  const item = session.promptQueue[idx];
  if (!item) return false;

  if (!dispatchQueuedText(session, item.text)) {
    addLog(`Failed to send queued prompt to [${session.tabId}]`, "warn");
    return false;
  }
  session.promptQueue.splice(idx, 1);
  cancelPromptQueueTimer(session.tabId);
  addLog(`Sent queued prompt now to [${session.tabId}]`, "info");
  return true;
}
