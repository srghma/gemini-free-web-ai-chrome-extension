import { assertNever } from "../../../../core/asserts";
import {
  type Except,
  Except_error,
  Except_getD,
  Except_isError,
  Except_ok,
  type Option,
  Option_isNone,
  Option_isSome,
  Option_none,
  Option_some,
} from "../../../../core/types";
import {
  type CommandParseOptions,
  extractBlockCommands,
  getCommandParseOptions,
  parseAutoExecCommandsFromTurn,
  resolveTurnManualCommands,
} from "../../../../shared/commandParser";
import { toolCallsToCommands } from "../../../../shared/toolCallMapper";
import { parseToolCalls } from "../../../../shared/toolCalls";
import type { ExtractedTurn, ParsedCommand } from "../../../../shared/types";
import { enqueueBatch } from "./orchestratorQueue";
import { broadcastUiState } from "./orchestratorTransport";
import { addLog } from "./state";
import type { TabSession } from "./types";

const SUPPORTED_CLICK_LANGS = new Set(["python", "bash", "node", "bun"]);

export type TurnDispatchPlan =
  | { t: "mark_handled"; turnId: string }
  | { t: "await_manual"; turnId: string; commandCount: number }
  | { t: "enqueue"; turnId: string; commands: ParsedCommand[] };

export interface BlockExecutionPlan {
  readonly commands: ParsedCommand[];
  readonly logMessage: (tabId: string) => string;
}

export interface SelectedBlockInput {
  readonly blockId?: string;
  readonly lang: string;
  readonly code: string;
}

export function planTurnDispatch(
  session: Pick<
    TabSession,
    "isPrinting" | "turns" | "pendingVariantChoice" | "handledTurnIds" | "provider" | "autoExecute"
  >,
): Option<TurnDispatchPlan> {
  if (session.isPrinting || session.turns.length === 0 || session.pendingVariantChoice) {
    return Option_none;
  }
  const latest = session.turns[session.turns.length - 1];
  if (!latest || latest.type === "user" || session.handledTurnIds.has(latest.id)) {
    return Option_none;
  }
  if (latest.status !== "completed") return Option_none;

  const cmds = Except_getD(
    parseAutoExecCommandsFromTurn(latest, getCommandParseOptions(session.provider)),
    [],
  );
  if (cmds.length === 0) {
    return Option_some({ t: "mark_handled", turnId: latest.id });
  }
  if (!session.autoExecute) {
    return Option_some({ t: "await_manual", turnId: latest.id, commandCount: cmds.length });
  }
  return Option_some({ t: "enqueue", turnId: latest.id, commands: cmds });
}

export function planTurnSelectedBlocksExecution(
  blocks: readonly SelectedBlockInput[],
  options?: CommandParseOptions,
): Except<string, BlockExecutionPlan & { readonly blockId?: string }> {
  const commands = blocks.flatMap((block) => extractBlockCommands(block.lang, block.code, options));
  if (commands.length === 0) {
    return Except_error("No executable commands in selected block(s)");
  }
  return Except_ok({
    commands,
    blockId: blocks.length === 1 ? blocks[0]?.blockId : undefined,
    logMessage: (tabId) =>
      `Manually dispatched ${commands.length} selected command(s) for [${tabId}]`,
  });
}

export function planCodeBlockExecution(
  lang: string,
  code: string,
): Except<string, BlockExecutionPlan> {
  const normalized = lang.trim().toLowerCase();
  if (normalized === "tool_calls" || normalized === "tool_call" || normalized === "toolcalls") {
    const parsed = parseToolCalls(code);
    if (!Option_isSome(parsed.toolCalls)) {
      return Except_error("No valid tool calls found in block");
    }
    const commands = toolCallsToCommands(parsed.toolCalls.v);
    if (commands.length === 0) {
      return Except_error("Tool calls could not be mapped to executable commands");
    }
    return Except_ok({
      commands,
      logMessage: (tabId) => `Queued ${commands.length} tool call(s) for [${tabId}]`,
    });
  }

  if (!SUPPORTED_CLICK_LANGS.has(normalized)) {
    return Except_error(`Unsupported code block language: ${lang}`);
  }
  if (!code.trim()) {
    return Except_error("Code block is empty");
  }

  return Except_ok({
    commands: [
      {
        lang: normalized as ParsedCommand["lang"],
        timeout: "1h",
        code,
        rawTrigger: `CLICK_${normalized.toUpperCase()}`,
        path: "",
      },
    ],
    logMessage: (tabId) => `Queued ${normalized.toUpperCase()} code block for [${tabId}]`,
  });
}

export function checkAndDispatchSettledTurns(session: TabSession): void {
  const plan = planTurnDispatch(session);
  if (Option_isNone(plan)) return;

  switch (plan.v.t) {
    case "mark_handled":
      session.handledTurnIds.add(plan.v.turnId);
      return;
    case "await_manual":
      addLog(
        `Auto-execute disabled: ${plan.v.commandCount} command(s) in turn ${plan.v.turnId.slice(-6)} awaiting manual run`,
        "warn",
      );
      return;
    case "enqueue":
      session.handledTurnIds.add(plan.v.turnId);
      addLog(
        `Found ${plan.v.commands.length} command(s) in turn ${plan.v.turnId.slice(-6)} for [${session.tabId}]`,
        "info",
      );
      enqueueBatch({
        tabId: session.tabId,
        commands: plan.v.commands,
        autoSubmit: true,
        action: "execute",
      });
      return;
    default:
      return assertNever(plan.v);
  }
}

export function dispatchCodeBlockExecution(
  session: TabSession,
  lang: string,
  code: string,
  blockId: string,
  autoSubmit = false,
): { ok: boolean; error: string } {
  const plan = planCodeBlockExecution(lang, code);
  if (Except_isError(plan)) {
    return { ok: false, error: plan.error };
  }

  addLog(plan.v.logMessage(session.tabId), "info");
  enqueueBatch({
    tabId: session.tabId,
    commands: plan.v.commands,
    autoSubmit,
    blockId,
    action: "execute",
  });
  broadcastUiState();
  return { ok: true, error: "" };
}

export function dispatchTurnManualCommands(
  session: TabSession,
  turn: ExtractedTurn,
  selectedBlocks?: readonly SelectedBlockInput[],
): boolean {
  const opts = getCommandParseOptions(session.provider);
  if (selectedBlocks && selectedBlocks.length > 0) {
    const plan = planTurnSelectedBlocksExecution(selectedBlocks, opts);
    if (Except_isError(plan)) return false;
    addLog(plan.v.logMessage(session.tabId), "info");
    enqueueBatch({
      tabId: session.tabId,
      commands: plan.v.commands,
      autoSubmit: true,
      blockId: plan.v.blockId,
      action: "execute",
    });
    broadcastUiState();
    return true;
  }

  const cmds = resolveTurnManualCommands(turn, opts);
  if (cmds.length === 0) return false;
  addLog(`Manually dispatched ${cmds.length} command(s) from turn ${turn.id.slice(-6)}`, "info");
  enqueueBatch({
    tabId: session.tabId,
    commands: cmds,
    autoSubmit: true,
    action: "execute",
  });
  broadcastUiState();
  return true;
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
