import { Except_getD } from "../../../../core/types";
import { getCommandParseOptions, parseCommandsFromTurn } from "../../../../shared/commandParser";
import type { ParsedCommand } from "../../../../shared/types";
import { enqueueBatch } from "./orchestratorQueue";
import { broadcastUiState } from "./orchestratorTransport";
import { addLog } from "./state";
import type { TabSession } from "./types";

const SUPPORTED_CLICK_LANGS = new Set(["python", "bash", "node", "bun"]);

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
