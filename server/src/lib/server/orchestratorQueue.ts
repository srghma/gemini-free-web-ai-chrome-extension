import type { ParsedCommand } from "../../../../shared/types";
import { formatExecutionReply, groupReplies } from "./formatter";
import { executeCd, executeDeleteFile, executeWriteFile } from "./fsOps";
import { logRawWs, logToFile } from "./logger";
import { executionQueue, idleWaiters, queueState } from "./orchestratorQueueState";
import { broadcastUiState, sendCodeBlockResult, sendToExtension } from "./orchestratorTransport";
import { schedulePromptQueueDrain } from "./promptQueue";
import { DEFAULT_TIMEOUT_MS, executeTask, parseTimeoutMs } from "./runner";
import { saveSettings } from "./settings";
import { addLog, bridgeState } from "./state";
import type { CommandBatch, ExecutionResult, TabSession } from "./types";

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
  const batchOutputs: string[] = [];
  let allOk = true;
  let anyTimedOut = false;
  let lastFailCode = 0;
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
      if (session) {
        session.tasksCompleted += 1;
        session.lastCommandFailed = false;
      }
      addLog(`SUCCESS ${cmd.lang.toUpperCase()} in ${elapsedSec}s`, "success");
    } else if (res.timedOut) {
      bridgeState.tasksFailed += 1;
      if (session) {
        session.tasksFailed += 1;
        session.lastCommandFailed = true;
      }
      addLog(`TIMEOUT ${cmd.lang.toUpperCase()} after ${elapsedSec}s`, "warn");
    } else {
      bridgeState.tasksFailed += 1;
      if (session) {
        session.tasksFailed += 1;
        session.lastCommandFailed = true;
      }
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

    if (!isOk) {
      allOk = false;
      if (res.timedOut) anyTimedOut = true;
      lastFailCode = res.exitCode;
    }
    if (total > 1) {
      batchOutputs.push(
        `[${i + 1}/${total}] ${cmd.lang.toUpperCase()} (exit ${res.exitCode})\n${res.output}`.trim(),
      );
    }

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
      const multi = total > 1;
      sendCodeBlockResult(tabId, batch.blockId, batch.action, {
        ok: multi ? allOk : !lastRes.timedOut && lastRes.exitCode === 0,
        exitCode: multi ? (allOk ? 0 : lastFailCode || 1) : lastRes.exitCode,
        timedOut: multi ? anyTimedOut : lastRes.timedOut,
        output: multi ? batchOutputs.join("\n\n") : lastRes.output,
        lang: multi ? "tool_calls" : (lastCmd?.lang ?? ""),
        path: lastCmd?.path ?? "",
        formattedReply: multi ? groupReplies(replies) : undefined,
      });
    }
  } else {
    let replySubmitted = false;
    const composite = groupReplies(replies);
    if (composite) {
      const sent = sendToExtension(tabId, {
        command: "submit_prompt",
        tabId,
        text: composite,
      });
      if (sent) {
        replySubmitted = true;
        addLog(`Dispatched grouped replies (${total} cmds) to prompt box [${tabId}]`, "success");
      }
    } else {
      addLog(`Batch completed with no reply output for [${tabId}]`, "info");
    }
    if (session && !replySubmitted && !executionQueue.some((b) => b.tabId === tabId)) {
      schedulePromptQueueDrain(session);
    }
  }

  broadcastUiState();
}

async function drainQueue(): Promise<void> {
  if (queueState.workerRunning) return;
  queueState.workerRunning = true;
  try {
    while (executionQueue.length > 0) {
      const next = executionQueue.shift();
      if (next) await processBatch(next);
    }
  } finally {
    queueState.workerRunning = false;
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
  if (!queueState.workerRunning && executionQueue.length === 0) return Promise.resolve();
  return new Promise((resolve) => idleWaiters.push(resolve));
}
