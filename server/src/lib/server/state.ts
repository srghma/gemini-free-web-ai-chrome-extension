import * as os from "node:os";
import type {
  ExtractedTurn,
  LogEntryDto,
  PreferenceVoteData,
  TabSessionDto,
  UiStateSnapshot,
} from "../../../../shared/types";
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
      handledVoteKeys: new Set(),
    };
    bridgeState.tabs.set(tabId, session);
  }
  return session;
}

export function extractFencedCodeBlocks(text: string): ExtractedTurn["codeBlocks"] {
  if (!text) return [];
  const blocks: ExtractedTurn["codeBlocks"] = [];
  const pattern = /```([a-zA-Z0-9_-]+)?\s*\r?\n([\s\S]*?)\r?\n```/g;
  for (const match of text.matchAll(pattern)) {
    const language = (match[1] ?? "").toLowerCase();
    const code = (match[2] ?? "").trim();
    if (code) blocks.push({ language, code });
  }
  return blocks;
}

export function mergeTabTurns(session: TabSession, rawTurns: ExtractedTurn[]): void {
  if (!rawTurns || rawTurns.length === 0) return;
  const resetOrder = rawTurns[0]?.id === "net_turn_0" || rawTurns.length >= session.turns.length;
  const turnOrder = resetOrder ? [] : session.turns.map((t) => t.id);
  const turnsMap = new Map(session.turns.map((t) => [t.id, t]));
  for (const rt of rawTurns) {
    if (!rt.id) continue;
    const existing = turnsMap.get(rt.id);
    const userContent = (rt.userContent ?? "").trim() || existing?.userContent || "";
    const thinkingContent = (rt.thinkingContent ?? "").trim() || existing?.thinkingContent || "";
    const chatContent = (rt.chatContent ?? "").trim() || existing?.chatContent || "";
    const parsedBlocks =
      rt.codeBlocks && rt.codeBlocks.length > 0
        ? rt.codeBlocks
        : chatContent
          ? extractFencedCodeBlocks(chatContent)
          : [];
    const codeBlocks = parsedBlocks.length > 0 ? parsedBlocks : (existing?.codeBlocks ?? []);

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

export function toTabDto(session: TabSession): TabSessionDto {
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
  };
}

export function toUiSnapshot(queueDepth: number): UiStateSnapshot {
  return {
    event: "ui_state",
    tasksCompleted: bridgeState.tasksCompleted,
    tasksFailed: bridgeState.tasksFailed,
    queueDepth,
    currentTask: bridgeState.currentTask,
    homeDir: os.homedir(),

    tabs: Array.from(bridgeState.tabs.values()).map(toTabDto),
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
