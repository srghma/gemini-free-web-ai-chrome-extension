import type { CodeBlockResultDto } from "../../../../shared/types";
import { formatExecutionReply } from "./formatter";
import { logRawWs, saveAndTruncateOutput } from "./logger";
import { executionQueue } from "./orchestratorQueueState";
import { bridgeState, toUiSnapshot } from "./state";

export function broadcastUiState(): void {
  if (bridgeState.uiSockets.size === 0) return;
  const tabQueueDepths = new Map<string, number>();
  for (const batch of executionQueue) {
    tabQueueDepths.set(batch.tabId, (tabQueueDepths.get(batch.tabId) ?? 0) + 1);
  }
  const payload = JSON.stringify(toUiSnapshot(executionQueue.length, tabQueueDepths));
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
    formattedReply?: string;
  },
): void {
  const truncated = saveAndTruncateOutput(opts.lang || action, opts.output, tabId);
  const formattedReply =
    opts.formattedReply !== undefined
      ? opts.formattedReply
      : action === "execute"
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
