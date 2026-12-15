import * as os from "node:os";
import type {
  ExtractedTurn,
  LogEntryDto,
  PreferenceVoteData,
  ServerConfigDto,
  TabSessionDto,
  UiStateSnapshot,
} from "../../../../shared/types";
import { scanResponseBlocks } from "../../../../shared/responseBlocks";
import { loadSettings } from "./settings";
import type { BridgeState, TabSession } from "./types";

export const bridgeState: BridgeState = {
  tabs: new Map(),
  extSockets: new Map(),
  uiSockets: new Set(),
  logs: [],
  tasksCompleted: 0,
  tasksFailed: 0,
  currentTask: null,
};

export function addLog(message: string, level: LogEntryDto["level"] = "info"): void {
  const ts = new Date().toTimeString().slice(0, 8);
  bridgeState.logs.push({ ts, level, message });
  if (bridgeState.logs.length > 300) {
    bridgeState.logs.splice(0, bridgeState.logs.length - 300);
  }
  console.log(`[${ts}] [${level.toUpperCase()}] ${message}`);
}

export function getOrCreateTab(tabId: string): TabSession {
  let session = bridgeState.tabs.get(tabId);
  if (!session) {
    const settings = loadSettings();
    session = {
      tabId,
      provider: "aistudio",
      title: "Chat",
      isPrinting: false,
      buttonLabel: "Run",
      promptText: "",
      cwd: settings.cwd,
      autoExecute: settings.autoExecute,
      lastSeen: new Date().toISOString().slice(0, 19),
      turns: [],
      preferenceVote: null,
      pendingVariantChoice: null,
      handledTurnIds: new Set(),
      editedTurnIds: new Set(),
      handledVoteKeys: new Set(),
      tasksCompleted: 0,
      tasksFailed: 0,
      promptQueue: [],
      lastCommandFailed: false,
    };
    bridgeState.tabs.set(tabId, session);
  }
  return session;
}

export function extractFencedCodeBlocks(text: string): ExtractedTurn["codeBlocks"] {
  if (!text) return [];
  return scanResponseBlocks(text)
    .filter(
      (seg): seg is Extract<typeof seg, { kind: "code" }> =>
        seg.kind === "code" && seg.closed && seg.code.trim().length > 0,
    )
    .map((seg) => ({ language: seg.language, code: seg.code.trim() }));
}

export function mergeTabTurns(session: TabSession, rawTurns: ExtractedTurn[]): void {
  if (!rawTurns || rawTurns.length === 0) return;
  const resetOrder = rawTurns[0]?.id === "net_turn_0" || rawTurns.length >= session.turns.length;
  const turnOrder = resetOrder ? [] : session.turns.map((t) => t.id);
  const turnsMap = new Map(session.turns.map((t) => [t.id, t]));
  for (const rt of rawTurns) {
    if (!rt.id) continue;
    const existing = turnsMap.get(rt.id);
    const isEdited = Boolean(existing && session.editedTurnIds.has(rt.id));
    const userContent = (rt.userContent ?? "").trim() || existing?.userContent || "";
    const thinkingContent = (rt.thinkingContent ?? "").trim() || existing?.thinkingContent || "";
    const chatContent = isEdited
      ? (existing?.chatContent ?? "")
      : (rt.chatContent ?? "").trim() || existing?.chatContent || "";
    const parsedBlocks =
      rt.codeBlocks && rt.codeBlocks.length > 0
        ? rt.codeBlocks
        : chatContent
          ? extractFencedCodeBlocks(chatContent)
          : [];
    const codeBlocks = isEdited
      ? (existing?.codeBlocks ?? [])
      : parsedBlocks.length > 0
        ? parsedBlocks
        : (existing?.codeBlocks ?? []);

    if (!userContent && !thinkingContent && !chatContent && codeBlocks.length === 0) continue;

    turnsMap.set(rt.id, {
      id: rt.id,
      type: rt.type || "ai_chat",
      status: rt.status || "completed",
      userContent,
      thinkingContent,
      chatContent,
      codeBlocks,
    });

    if (!turnOrder.includes(rt.id)) turnOrder.push(rt.id);
  }
  session.turns = turnOrder
    .map((id) => turnsMap.get(id))
    .filter((t): t is ExtractedTurn => t !== undefined);
}

export function editTabTurn(session: TabSession, turnId: string, chatContent: string): boolean {
  const turn = session.turns.find((t) => t.id === turnId);
  if (!turn) return false;
  turn.chatContent = chatContent;
  turn.codeBlocks = extractFencedCodeBlocks(chatContent);
  session.editedTurnIds.add(turnId);
  return true;
}

export function toTabDto(session: TabSession, tabQueueDepth = 0): TabSessionDto {
  return {
    tabId: session.tabId,
    provider: session.provider,
    title: session.title,
    isPrinting: session.isPrinting,
    buttonLabel: session.buttonLabel,
    promptText: session.promptText,
    cwd: session.cwd,
    autoExecute: session.autoExecute,
    lastSeen: session.lastSeen,
    turns: session.turns,
    pendingVariantChoice: session.pendingVariantChoice,
    tasksCompleted: session.tasksCompleted,
    tasksFailed: session.tasksFailed,
    queueDepth: tabQueueDepth,
    promptQueue: session.promptQueue.map((item) => ({ ...item })),
  };
}

export function toUiSnapshot(
  queueDepth: number,
  tabQueueDepths?: ReadonlyMap<string, number>,
): UiStateSnapshot {
  const settings = loadSettings();
  const serverConfig: ServerConfigDto = {
    promptQueue: settings.promptQueue,
    logRotation: settings.logRotation,
  };
  return {
    event: "ui_state",
    tasksCompleted: bridgeState.tasksCompleted,
    tasksFailed: bridgeState.tasksFailed,
    queueDepth,
    currentTask: bridgeState.currentTask,
    homeDir: os.homedir(),
    serverConfig,

    tabs: Array.from(bridgeState.tabs.values()).map((tab) =>
      toTabDto(tab, tabQueueDepths?.get(tab.tabId) ?? 0),
    ),
    logs: bridgeState.logs,
  };
}

export function normalizeVote(
  raw: PreferenceVoteData | null | undefined,
): PreferenceVoteData | null {
  if (!raw) return null;
  return {
    question: raw.question || "Which response do you prefer?",
    options: (raw.options ?? []).map((opt, idx) => ({
      index: opt.index ?? idx,
      side: opt.side === "right" ? "right" : "left",
      text: opt.text ?? "",
    })),
    hasSubmitButton: raw.hasSubmitButton ?? true,
    isSubmitDisabled: raw.isSubmitDisabled ?? false,
  };
}
