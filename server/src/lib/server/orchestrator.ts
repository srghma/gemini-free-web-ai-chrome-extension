import { Except_getD } from "../../../../core/types";
import { getCommandParseOptions, parseCommandsFromTurn } from "../../../../shared/commandParser";
import type {
  CodeBlockResultDto,
  ParsedCommand,
  PreferenceVoteData,
} from "../../../../shared/types";
import { formatExecutionReply, groupReplies } from "./formatter";
import { executeCd, executeDeleteFile, executeWriteFile } from "./fsOps";
import { logRawWs, logToFile, saveAndTruncateOutput, triggerDesktopNotification } from "./logger";
import { DEFAULT_TIMEOUT_MS, executeTask, parseTimeoutMs } from "./runner";
import { addLog, bridgeState, extractFencedCodeBlocks, normalizeVote, toUiSnapshot } from "./state";
import { saveSettings } from "./settings";
import type { CommandBatch, ExecutionResult, TabSession } from "./types";

const SUPPORTED_CLICK_LANGS = new Set(["python", "bash", "node", "bun"]);

const executionQueue: CommandBatch[] = [];
let workerRunning = false;
const idleWaiters: Array<() => void> = [];

export function broadcastUiState(): void {
  if (bridgeState.uiSockets.size === 0) return;
  const payload = JSON.stringify(toUiSnapshot(executionQueue.length));
  for (const ws of bridgeState.uiSockets) {
    try {
      ws.send(payload);
    } catch {
      bridgeState.uiSockets.delete(ws);
    }
  }
}

export function broadcastUiEvent(payloadObj: Record<string, unknown>): void {
  if (bridgeState.uiSockets.size === 0) return;
  const payload = JSON.stringify(payloadObj);
  for (const ws of bridgeState.uiSockets) {
    try {
      ws.send(payload);
    } catch {
      bridgeState.uiSockets.delete(ws);
    }
  }
}

export function sendToExtension(tabId: string, payloadObj: Record<string, unknown>): boolean {
  const ws = bridgeState.extSockets.get(tabId);
  if (!ws) return false;
  try {
    const raw = JSON.stringify(payloadObj);
    ws.send(raw);
    logRawWs("SEND", tabId, raw);
    return true;
  } catch {
    return false;
  }
}

export function sendCodeBlockResult(
  tabId: string,
  blockId: string,
  action: "execute" | "write",
  opts: {
    ok: boolean;
    exitCode: number;
    timedOut: boolean;
    output: string;
    lang?: string;
    path?: string;
  },
): void {
  const truncated = saveAndTruncateOutput(opts.lang || action, opts.output, tabId);
  const formattedReply =
    action === "execute"
      ? formatExecutionReply(
          opts.lang || "python",
          {
            output: opts.output,
            timedOut: opts.timedOut,
            exitCode: opts.exitCode,
          },
          tabId,
        )
      : "";
  const dto: CodeBlockResultDto = {
    command: "code_block_result",
    tabId,
    blockId,
    action,
    ok: opts.ok,
    exitCode: opts.exitCode,
    timedOut: opts.timedOut,
    output: truncated,
    lang: opts.lang ?? "",
    path: opts.path ?? "",
    formattedReply,
  };
  broadcastUiEvent({ event: "ui_code_block_result", ...dto });
}

export async function dispatchCommand(
  cmd: ParsedCommand,
  session: TabSession | undefined,
  timeoutMs: number,
  onChunk?: (streamType: "o" | "e", text: string) => void,
): Promise<ExecutionResult> {
  if (cmd.lang === "cd") {
    if (!session) return { output: "[e]No session", timedOut: false, exitCode: 1 };
    const res = executeCd(session, cmd.code);
    if (res.exitCode === 0) {
      saveSettings({ cwd: session.cwd });
    }
    return res;
  }
  if (cmd.lang === "write_file") {
    return executeWriteFile(session, cmd.path, cmd.code);
  }
  if (cmd.lang === "delete_file") {
    return executeDeleteFile(session, cmd.path);
  }
  return executeTask(cmd.lang, cmd.code, timeoutMs, session?.cwd, onChunk);
}

async function processBatch(batch: CommandBatch): Promise<void> {
  const { tabId, commands } = batch;
  const session = bridgeState.tabs.get(tabId);
  const total = commands.length;

  addLog(`Processing batch of ${total} command(s) for [${tabId}]`, "info");
  broadcastUiState();

  const replies: string[] = [];
  let lastCmd: ParsedCommand | undefined;
  let lastRes: ExecutionResult | undefined;

  for (let i = 0; i < total; i += 1) {
    const cmd = commands[i];
    if (!cmd) continue;

    const timeoutMs = parseTimeoutMs(cmd.timeout, DEFAULT_TIMEOUT_MS);
    const start = Date.now();
    const tail: string[] = [];

    bridgeState.currentTask = {
      tabId,
      lang: cmd.lang,
      timeout: timeoutMs / 1000,
      start: start / 1000,
      idx: i + 1,
      total,
      tail: [],
    };
    addLog(`[${i + 1}/${total}] Executing ${cmd.lang.toUpperCase()}`, "info");
    broadcastUiState();

    logToFile(
      `EXECUTE [${tabId}] (${i + 1}/${total}) ${cmd.lang.toUpperCase()}\n--- CODE ---\n${cmd.code}\n--- END CODE ---`,
    );
    logRawWs("EVENT", tabId, `TASK_START (${i + 1}/${total}): ${cmd.lang.toUpperCase()}`);

    sendToExtension(tabId, {
      status: "running",
      type: cmd.lang,
      timeout: `${timeoutMs / 1000}s`,
    });

    const res = await dispatchCommand(cmd, session, timeoutMs, (streamType, chunk) => {
      for (const line of chunk.split(/\r?\n/)) {
        if (line.trim()) {
          tail.push(`${streamType === "e" ? "[e]" : ""}${line}`);
          if (tail.length > 15) tail.shift();
        }
      }
      if (bridgeState.currentTask) {
        bridgeState.currentTask.tail = [...tail];
        broadcastUiState();
      }
    });

    lastCmd = cmd;
    lastRes = res;
    const elapsedSec = ((Date.now() - start) / 1000).toFixed(2);
    bridgeState.currentTask = null;

    const isOk = !res.timedOut && res.exitCode === 0;
    if (isOk) {
      bridgeState.tasksCompleted += 1;
      addLog(`SUCCESS ${cmd.lang.toUpperCase()} in ${elapsedSec}s`, "success");
    } else if (res.timedOut) {
      bridgeState.tasksFailed += 1;
      addLog(`TIMEOUT ${cmd.lang.toUpperCase()} after ${elapsedSec}s`, "warn");
    } else {
      bridgeState.tasksFailed += 1;
      addLog(`EXIT ${res.exitCode} ${cmd.lang.toUpperCase()} in ${elapsedSec}s`, "error");
    }

    logToFile(
      `RESULT [${tabId}] (${i + 1}/${total}) Exit ${res.exitCode} in ${elapsedSec}s\n--- OUTPUT ---\n${res.output}\n--- END OUTPUT ---\n`,
    );
    logRawWs(
      "EVENT",
      tabId,
      `TASK_END (${i + 1}/${total}): Exit ${res.exitCode} in ${elapsedSec}s`,
    );

    const reply = formatExecutionReply(cmd.lang, res, tabId);
    if (reply) replies.push(reply);
    broadcastUiState();

    if (!isOk) {
      addLog(`Command ${i + 1}/${total} failed, aborting remaining commands in batch`, "error");
      break;
    }
  }

  if (!batch.autoSubmit) {
    if (batch.blockId && lastRes) {
      sendCodeBlockResult(tabId, batch.blockId, batch.action, {
        ok: !lastRes.timedOut && lastRes.exitCode === 0,
        exitCode: lastRes.exitCode,
        timedOut: lastRes.timedOut,
        output: lastRes.output,
        lang: lastCmd?.lang ?? "",
        path: lastCmd?.path ?? "",
      });
    }
  } else {
    const composite = groupReplies(replies);
    if (composite) {
      const sent = sendToExtension(tabId, {
        command: "submit_prompt",
        tabId,
        text: composite,
      });
      if (sent) {
        addLog(`Dispatched grouped replies (${total} cmds) to prompt box [${tabId}]`, "success");
      }
    } else {
      addLog(`Batch completed with no reply output for [${tabId}]`, "info");
    }
  }

  broadcastUiState();
}

async function drainQueue(): Promise<void> {
  if (workerRunning) return;
  workerRunning = true;
  try {
    while (executionQueue.length > 0) {
      const next = executionQueue.shift();
      if (next) await processBatch(next);
    }
  } finally {
    workerRunning = false;
    while (idleWaiters.length > 0) {
      idleWaiters.shift()?.();
    }
  }
}

export function enqueueBatch(batch: CommandBatch): void {
  executionQueue.push(batch);
  void drainQueue();
}

export function waitForQueueIdle(): Promise<void> {
  if (!workerRunning && executionQueue.length === 0) return Promise.resolve();
  return new Promise((resolve) => idleWaiters.push(resolve));
}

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
    // Do NOT mark handled: the user may enable auto-execute later, and
    // ui_set_auto_execute re-runs checkAndDispatchSettledTurns so this turn
    // can still be dispatched. Marking it here was the same bug as in
    // checkAndDispatchSettledTurns.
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

export function checkAndDispatchSettledTurns(session: TabSession): void {
  if (session.isPrinting || session.turns.length === 0 || session.pendingVariantChoice) return;
  const latest = session.turns[session.turns.length - 1];
  if (!latest || latest.type === "user" || session.handledTurnIds.has(latest.id)) return;

  if (latest.status !== "completed") return;

  const cmds = Except_getD(
    parseCommandsFromTurn(latest, getCommandParseOptions(session.provider)),
    [],
  );

  if (cmds.length === 0) {
    session.handledTurnIds.add(latest.id);
    return;
  }

  if (!session.autoExecute) {
    addLog(
      `Auto-execute disabled: ${cmds.length} command(s) in turn ${latest.id.slice(-6)} awaiting manual run`,
      "warn",
    );
    return;
  }

  session.handledTurnIds.add(latest.id);
  addLog(
    `Found ${cmds.length} command(s) in turn ${latest.id.slice(-6)} for [${session.tabId}]`,
    "info",
  );
  enqueueBatch({ tabId: session.tabId, commands: cmds, autoSubmit: true, action: "execute" });
}

export function dispatchCodeBlockExecution(
  session: TabSession,
  lang: string,
  code: string,
  blockId: string,
  autoSubmit = false,
): { ok: boolean; error: string } {
  const normalized = lang.trim().toLowerCase();
  if (!SUPPORTED_CLICK_LANGS.has(normalized)) {
    return { ok: false, error: `Unsupported code block language: ${lang}` };
  }
  if (!code.trim()) {
    return { ok: false, error: "Code block is empty" };
  }

  addLog(`Queued ${normalized.toUpperCase()} code block for [${session.tabId}]`, "info");
  enqueueBatch({
    tabId: session.tabId,
    commands: [
      {
        lang: normalized as ParsedCommand["lang"],
        timeout: "1h",
        code,
        rawTrigger: `CLICK_${normalized.toUpperCase()}`,
        path: "",
      },
    ],
    autoSubmit,
    blockId,
    action: "execute",
  });
  broadcastUiState();
  return { ok: true, error: "" };
}

export function dispatchCodeBlockWrite(
  session: TabSession,
  filePath: string,
  code: string,
  blockId: string,
): { ok: boolean; error: string } {
  const cleaned = filePath.trim();
  if (!cleaned) return { ok: false, error: "File path is empty" };

  addLog(`Queued WRITE (${cleaned}) for [${session.tabId}]`, "info");
  enqueueBatch({
    tabId: session.tabId,
    commands: [
      {
        lang: "write_file",
        timeout: "10s",
        code,
        rawTrigger: "CLICK_WRITE",
        path: cleaned,
      },
    ],
    autoSubmit: false,
    blockId,
    action: "write",
  });
  broadcastUiState();
  return { ok: true, error: "" };
}
