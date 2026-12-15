import * as fs from "node:fs";
import * as path from "node:path";
import type {
  ExtractedTurn,
  LogRotationConfig,
  PreferenceVoteData,
  PromptQueueConfig,
} from "../../../../shared/types";
import { REPO_ROOT } from "./env";
import { applyWriteFiles, executeCd, listDirectories, planWriteFiles } from "./fsOps";
import { logRawWs } from "./logger";
import {
  applyUserVariantChoice,
  broadcastUiState,
  checkAndDispatchSettledTurns,
  dispatchCodeBlockExecution,
  dispatchCodeBlockWrite,
  dispatchTurnManualCommands,
  enqueueBatch,
  handlePreferenceVote,
  sendCodeBlockResult,
  sendToExtension,
} from "./orchestrator";
import {
  cancelPromptQueueTimer,
  clearPromptQueue,
  enqueuePrompt,
  moveQueuedPrompt,
  removeQueuedPrompt,
  schedulePromptQueueDrain,
  sendQueuedPromptNow,
  updateQueuedPrompt,
} from "./promptQueue";
import { addLog, bridgeState, editTabTurn, getOrCreateTab, mergeTabTurns } from "./state";
import { saveSettings } from "./settings";
import type { BridgeSocket } from "./types";

const EXPORTS_DIR = path.join(REPO_ROOT, "exports");

export function handleExtensionMessage(ws: BridgeSocket, rawText: string): void {
  logRawWs("RECV", ws.data.tabId ?? "unknown", rawText);

  let data: Record<string, unknown>;
  try {
    data = JSON.parse(rawText) as Record<string, unknown>;
  } catch (err) {
    addLog(`Ignored invalid JSON frame: ${String(err)}`, "warn");
    return;
  }

  const event = typeof data.event === "string" ? data.event : "";
  const tabId = (typeof data.tabId === "string" ? data.tabId : ws.data.tabId) ?? "";

  if (event === "tab_connected" && tabId) {
    ws.data.tabId = tabId;
    bridgeState.extSockets.set(tabId, ws);
    const session = getOrCreateTab(tabId);
    if (typeof data.provider === "string" && data.provider) session.provider = data.provider;
    session.title = typeof data.title === "string" ? data.title : "Chat";
    session.promptText = typeof data.promptText === "string" ? data.promptText : "";
    session.buttonLabel = typeof data.buttonLabel === "string" ? data.buttonLabel : "Run";
    session.lastSeen = new Date().toISOString().slice(0, 19);

    if (Array.isArray(data.turns)) {
      mergeTabTurns(session, data.turns as ExtractedTurn[]);
    }
    // On (re)connect the extension replays the page's full turn history. Those
    // turns are history: never retroactively auto-execute them. Mark them all as
    // already handled so only turns that settle *live* (via tab_chat_update) can
    // trigger auto-mode. This prevents a server restart (e.g. `just dev`) from
    // re-dispatching the last AI turn and submitting stale output as a new prompt.
    for (const t of session.turns) session.handledTurnIds.add(t.id);
    handlePreferenceVote(session, data.preferenceVote as PreferenceVoteData | null | undefined);

    addLog(
      `Chrome tab connected: [${tabId}] (${session.title}) - ${session.turns.length} turns`,
      "success",
    );
    broadcastUiState();
    return;
  }

  if (!tabId) return;

  if (event === "tab_chat_update") {
    bridgeState.extSockets.set(tabId, ws);
    const session = getOrCreateTab(tabId);
    if (typeof data.provider === "string" && data.provider) session.provider = data.provider;
    if (typeof data.isPrinting === "boolean") session.isPrinting = data.isPrinting;
    if (typeof data.buttonLabel === "string") session.buttonLabel = data.buttonLabel;
    if (typeof data.promptText === "string") session.promptText = data.promptText;
    session.lastSeen = new Date().toISOString().slice(0, 19);

    if (Array.isArray(data.turns)) {
      mergeTabTurns(session, data.turns as ExtractedTurn[]);
    }
    if ("preferenceVote" in data) {
      handlePreferenceVote(session, data.preferenceVote as PreferenceVoteData | null | undefined);
    }
    checkAndDispatchSettledTurns(session);
    schedulePromptQueueDrain(session);
    broadcastUiState();
    return;
  }

  if (event === "export_chat_json" && data.exportJson) {
    fs.mkdirSync(EXPORTS_DIR, { recursive: true });
    const ts = new Date().toISOString().replace(/[:.]/g, "-");
    const outPath = path.join(EXPORTS_DIR, `${tabId}_${ts}.json`);
    fs.writeFileSync(outPath, JSON.stringify(data.exportJson, null, 2), "utf-8");
    addLog(`Saved chat JSON export for [${tabId}] -> ${path.basename(outPath)}`, "success");
    broadcastUiState();
    return;
  }

  if (event === "tab_disconnected") {
    cancelPromptQueueTimer(tabId);
    bridgeState.tabs.delete(tabId);
    bridgeState.extSockets.delete(tabId);
    addLog(`Tab disabled manually by user: [${tabId}]`, "info");
    broadcastUiState();
  }
}

export function handleUiMessage(ws: BridgeSocket, rawText: string): void {
  let data: Record<string, unknown>;
  try {
    data = JSON.parse(rawText) as Record<string, unknown>;
  } catch {
    return;
  }

  const event = typeof data.event === "string" ? data.event : "";
  const reqId = typeof data.reqId === "string" ? data.reqId : "";
  const tabId = typeof data.tabId === "string" ? data.tabId : "";
  const session = tabId ? bridgeState.tabs.get(tabId) : undefined;

  if (event === "ui_get_state") {
    broadcastUiState();
    return;
  }

  if (event === "ui_list_dirs") {
    const partial = typeof data.partial === "string" ? data.partial : "";
    ws.send(
      JSON.stringify({
        event: "ui_dirs_result",
        reqId,
        tabId,
        partial,
        dirs: listDirectories(session, partial),
      }),
    );
    return;
  }

  if (event === "ui_set_cwd" && session) {
    const targetCwd = typeof data.cwd === "string" ? data.cwd.trim() : "";
    const res = executeCd(session, targetCwd);
    const ok = res.exitCode === 0;
    if (ok) {
      saveSettings({ cwd: session.cwd });
    }
    addLog(
      ok ? `[${tabId}] pwd -> ${session.cwd}` : `[${tabId}] cd failed: ${res.output}`,
      ok ? "info" : "error",
    );
    ws.send(
      JSON.stringify({
        event: "ui_cwd_result",
        reqId,
        tabId,
        ok,
        cwd: session.cwd,
        error: ok ? "" : res.output,
      }),
    );
    broadcastUiState();
    return;
  }

  if (event === "ui_set_auto_execute" && session) {
    session.autoExecute = Boolean(data.autoExecute ?? true);
    saveSettings({ autoExecute: session.autoExecute });
    addLog(`[${tabId}] Auto-execute ${session.autoExecute ? "enabled" : "paused"}`, "info");
    // Enabling auto-execute must dispatch turns that already arrived while it
    // was off (checkAndDispatchSettledTurns deliberately leaves them unmarked).
    if (session.autoExecute) checkAndDispatchSettledTurns(session);
    broadcastUiState();
    return;
  }

  if (event === "ui_execute_block" && session) {
    const blockId = typeof data.blockId === "string" ? data.blockId : `ui_${Date.now()}`;
    const lang = typeof data.lang === "string" ? data.lang : "";
    const code = typeof data.code === "string" ? data.code : "";
    const autoSubmit = Boolean(data.autoSubmit ?? false);
    const res = dispatchCodeBlockExecution(session, lang, code, blockId, autoSubmit);
    if (!res.ok) {
      sendCodeBlockResult(tabId, blockId, "execute", {
        ok: false,
        exitCode: 1,
        timedOut: false,
        output: res.error,
        lang,
      });
    }
    return;
  }

  if (event === "ui_write_block" && session) {
    const blockId = typeof data.blockId === "string" ? data.blockId : `ui_${Date.now()}`;
    const targetPath = typeof data.path === "string" ? data.path : "";
    const code = typeof data.code === "string" ? data.code : "";
    const res = dispatchCodeBlockWrite(session, targetPath, code, blockId);
    if (!res.ok) {
      sendCodeBlockResult(tabId, blockId, "write", {
        ok: false,
        exitCode: 1,
        timedOut: false,
        output: res.error,
        path: targetPath,
      });
    }
    return;
  }

  if (event === "ui_edit_turn" && session) {
    const turnId = typeof data.turnId === "string" ? data.turnId : "";
    const chatContent = typeof data.chatContent === "string" ? data.chatContent : "";
    if (turnId && editTabTurn(session, turnId, chatContent)) {
      addLog(`[${tabId}] Edited turn ${turnId}`, "info");
      broadcastUiState();
    }
    return;
  }

  if (event === "ui_run_turn_commands" && session) {
    const turnId = typeof data.turnId === "string" ? data.turnId : "";
    const turn = session.turns.find((t) => t.id === turnId);
    if (turn) {
      const selectedBlocks = Array.isArray(data.selectedBlocks)
        ? (data.selectedBlocks as Array<{ blockId?: unknown; lang?: unknown; code?: unknown }>)
            .filter((b) => b && typeof b === "object")
            .map((b) => ({
              blockId: typeof b.blockId === "string" ? b.blockId : undefined,
              lang: typeof b.lang === "string" ? b.lang : "",
              code: typeof b.code === "string" ? b.code : "",
            }))
        : undefined;
      dispatchTurnManualCommands(session, turn, selectedBlocks);
    }
    return;
  }

  if (event === "ui_plan_extract") {
    const items = Array.isArray(data.items)
      ? (data.items as Array<{
          relativePath?: string;
          path?: string;
          content?: string;
        }>)
      : [];
    const planned = planWriteFiles(session, items);
    ws.send(
      JSON.stringify({
        event: "ui_extract_plan",
        reqId,
        tabId,
        cwd: session?.cwd ?? "",
        planned,
      }),
    );
    return;
  }

  if (event === "ui_apply_extract") {
    const items = Array.isArray(data.items)
      ? (data.items as Array<{
          relativePath?: string;
          path?: string;
          content?: string;
        }>)
      : [];
    const results = applyWriteFiles(session, items);
    const okCount = results.filter((r) => r.ok).length;
    addLog(
      `Extracted/wrote ${okCount}/${results.length} file(s)`,
      okCount === results.length ? "success" : "warn",
    );
    ws.send(JSON.stringify({ event: "ui_extract_applied", reqId, tabId, results }));
    broadcastUiState();
    return;
  }

  if (event === "ui_select_variant" && session) {
    const idx = typeof data.variantIndex === "number" ? data.variantIndex : 0;
    applyUserVariantChoice(session, idx);
    return;
  }

  if (event === "ui_submit_prompt" && session) {
    const text = typeof data.text === "string" ? data.text : "";
    if (
      text &&
      sendToExtension(session.tabId, {
        command: "submit_prompt",
        tabId: session.tabId,
        text,
      })
    ) {
      session.lastCommandFailed = false;
      cancelPromptQueueTimer(session.tabId);
      addLog(`Submitted prompt from Web UI to [${session.tabId}]`, "info");
      broadcastUiState();
    }
    return;
  }

  if (event === "ui_enqueue_prompt" && session) {
    const text = typeof data.text === "string" ? data.text : "";
    if (enqueuePrompt(session, text)) {
      broadcastUiState();
    }
    return;
  }

  if (event === "ui_remove_queued_prompt" && session) {
    const id =
      typeof data.id === "string" ? data.id : typeof data.itemId === "string" ? data.itemId : "";
    if (id && removeQueuedPrompt(session, id)) {
      broadcastUiState();
    }
    return;
  }

  if (event === "ui_update_queued_prompt" && session) {
    const id =
      typeof data.id === "string" ? data.id : typeof data.itemId === "string" ? data.itemId : "";
    const text = typeof data.text === "string" ? data.text : "";
    if (id && updateQueuedPrompt(session, id, text)) {
      broadcastUiState();
    }
    return;
  }

  if (event === "ui_clear_prompt_queue" && session) {
    if (clearPromptQueue(session) > 0) {
      broadcastUiState();
    }
    return;
  }

  if (event === "ui_move_queued_prompt" && session) {
    const id =
      typeof data.id === "string" ? data.id : typeof data.itemId === "string" ? data.itemId : "";
    const direction = data.direction === "up" ? "up" : data.direction === "down" ? "down" : null;
    if (id && direction && moveQueuedPrompt(session, id, direction)) {
      broadcastUiState();
    }
    return;
  }

  if (event === "ui_send_queued_prompt_now" && session) {
    const id =
      typeof data.id === "string"
        ? data.id
        : typeof data.itemId === "string"
          ? data.itemId
          : undefined;
    if (sendQueuedPromptNow(session, id)) {
      broadcastUiState();
    }
    return;
  }

  if (event === "ui_set_server_config") {
    const promptQueue =
      data.promptQueue && typeof data.promptQueue === "object"
        ? (data.promptQueue as Partial<PromptQueueConfig>)
        : undefined;
    const logRotation =
      data.logRotation && typeof data.logRotation === "object"
        ? (data.logRotation as Partial<LogRotationConfig>)
        : undefined;
    saveSettings({ promptQueue, logRotation });
    addLog("Updated server configuration", "info");
    for (const tab of bridgeState.tabs.values()) {
      schedulePromptQueueDrain(tab, { reschedule: true });
    }
    broadcastUiState();
    return;
  }

  if (event === "ui_export_tab" && session) {
    if (
      sendToExtension(session.tabId, {
        command: "trigger_export",
        tabId: session.tabId,
      })
    ) {
      addLog(`Requested export for [${session.tabId}]`, "info");
      broadcastUiState();
    }
  }
}
