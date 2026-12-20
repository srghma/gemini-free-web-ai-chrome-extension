import type { ExtractApplyResultItem } from "../../../../shared/frontend/apply_extract/out";
import type { FrontendWsIn } from "../../../../shared/frontend/envelope/in";
import type { FrontendWsOut } from "../../../../shared/frontend/envelope/out";
import type {
  ActiveTaskDto,
  CodeBlockResultDto,
  GetStateOut,
  LogEntryDto,
} from "../../../../shared/frontend/get_state/out";
import type { ServerConfigDto } from "../../../../shared/frontend/settings/global";
import type { TabSessionDto } from "../../../../shared/frontend/settings/chat";
import type { PromptQueueConfig } from "../../../../shared/frontend/settings/global";
import type { MoveDirection } from "../../../../shared/frontend/move_queued_prompt/in";
import type { PlannedWriteItem } from "../../../../shared/frontend/plan_extract/out";
import type { SelectedBlockInput } from "../../../../shared/frontend/run_turn_commands/in";
import type { SetServerConfigIn } from "../../../../shared/frontend/set_server_config/in";
import type { SetChatTimeoutIn } from "../../../../shared/frontend/set_chat_timeout/in";
import type { ValidMinutesDuration } from "../../../../shared/common/valid_minutes_duration";

const SELECTED_TAB_STORAGE_KEY = "gemini_bridge_selected_tab_v1";
const MAX_CLIENT_LOGS = 300;

function loadPreferredTabId(): string {
  if (typeof localStorage === "undefined") return "";
  try {
    return localStorage.getItem(SELECTED_TAB_STORAGE_KEY) ?? "";
  } catch {
    return "";
  }
}

function savePreferredTabId(tabId: string): void {
  if (typeof localStorage === "undefined") return;
  try {
    if (tabId) {
      localStorage.setItem(SELECTED_TAB_STORAGE_KEY, tabId);
    } else {
      localStorage.removeItem(SELECTED_TAB_STORAGE_KEY);
    }
  } catch {
    // Ignore storage errors
  }
}

function sortTabsByCreatedAt(tabs: TabSessionDto[]): TabSessionDto[] {
  return tabs.slice().sort((a, b) => a.createdAt - b.createdAt);
}

export interface ExtractModalState {
  open: boolean;
  tabId: string;
  cwd: string;
  loading: boolean;
  applying: boolean;
  planned: PlannedWriteItem[];
  selected: Record<string, boolean>;
  results: ExtractApplyResultItem[] | null;
}

class BridgeUiStore {
  connected = $state(false);
  tasksCompleted = $state(0);
  tasksFailed = $state(0);
  queueDepth = $state(0);
  currentTask = $state<ActiveTaskDto | null>(null);
  homeDir = $state("");
  serverConfig = $state<ServerConfigDto>({
    autoExecute: true,
    batchFailurePolicy: "continueAll",
    maxRpm: 15,
    defaultTimeout: 0 as ValidMinutesDuration,
    deepseekContinueDelayMs: 3000,
    promptQueue: {
      autoSend: true,
      onlyIfNoCommands: true,
      combineAll: false,
      delayMs: 500,
      pauseOnError: true,
    },
    logRotation: {
      maxLines: 1_000_000,
      maxChars: 50_000_000,
      maxBackups: 3,
    },
  });

  tabs = $state<TabSessionDto[]>([]);
  logs = $state<LogEntryDto[]>([]);
  selectedTabId = $state<string>(loadPreferredTabId());
  private preferredTabId = loadPreferredTabId();
  dirSuggestions = $state<string[]>([]);
  cwdError = $state<string>("");
  codeResults = $state<Record<string, CodeBlockResultDto>>({});
  runningBlocks = $state<Record<string, boolean>>({});
  hiddenFinishedBlockIds = $state<Record<string, boolean>>({});
  extractModal = $state<ExtractModalState>({
    open: false,
    tabId: "",
    cwd: "",
    loading: false,
    applying: false,
    planned: [],
    selected: {},
    results: null,
  });

  exportNotice = $state<{ ok: boolean; message: string } | null>(null);
  private exportNoticeTimer: ReturnType<typeof setTimeout> | null = null;

  private showExportNotice(ok: boolean, message: string): void {
    this.exportNotice = { ok, message };
    if (this.exportNoticeTimer) clearTimeout(this.exportNoticeTimer);
    this.exportNoticeTimer = setTimeout(() => {
      this.exportNotice = null;
      this.exportNoticeTimer = null;
    }, 8000);
  }

  private socket: WebSocket | null = null;
  private reconnectTimer: ReturnType<typeof setTimeout> | null = null;
  private manuallyDisconnected = false;

  get selectedTab(): TabSessionDto | null {
    if (this.tabs.length === 0) return null;
    return this.tabs.find((t) => t.tabId === this.selectedTabId) ?? this.tabs[0] ?? null;
  }

  connect(): void {
    if (typeof window === "undefined" || this.socket) return;
    this.manuallyDisconnected = false;
    const proto = window.location.protocol === "https:" ? "wss:" : "ws:";
    const wsUrl = `${proto}//${window.location.host}/ui`;
    const ws = new WebSocket(wsUrl);
    this.socket = ws;

    ws.onopen = () => {
      this.connected = true;
    };

    ws.onmessage = (ev: MessageEvent<string>) => {
      try {
        const msg = JSON.parse(ev.data) as FrontendWsOut;
        this.applyEvent(msg);
      } catch (err) {
        console.error("[BridgeUI] Failed to handle WS message:", err, ev.data);
      }
    };

    ws.onclose = () => {
      this.connected = false;
      this.socket = null;
      if (!this.manuallyDisconnected && !this.reconnectTimer) {
        this.reconnectTimer = setTimeout(() => {
          this.reconnectTimer = null;
          this.connect();
        }, 1500);
      }
    };

    ws.onerror = () => {
      ws.close();
    };
  }

  disconnect(): void {
    this.manuallyDisconnected = true;
    if (this.reconnectTimer) {
      clearTimeout(this.reconnectTimer);
      this.reconnectTimer = null;
    }
    this.socket?.close();
    this.socket = null;
    this.connected = false;
  }

  private reconcileSelectedTab(): void {
    if (this.preferredTabId && this.tabs.some((t) => t.tabId === this.preferredTabId)) {
      this.selectedTabId = this.preferredTabId;
    } else if (!this.selectedTabId || !this.tabs.some((t) => t.tabId === this.selectedTabId)) {
      this.selectedTabId = this.tabs[0]?.tabId ?? "";
    }
  }

  private applySnapshot(snap: GetStateOut): void {
    this.tasksCompleted = snap.tasksCompleted;
    this.tasksFailed = snap.tasksFailed;
    this.queueDepth = snap.queueDepth;
    this.currentTask = snap.currentTask;
    this.homeDir = snap.homeDir ?? "";
    this.serverConfig = snap.serverConfig;
    this.tabs = sortTabsByCreatedAt(snap.tabs);
    this.logs = snap.logs;

    const nextResults: Record<string, CodeBlockResultDto> = {};
    for (const r of snap.codeResults) {
      nextResults[r.blockId] = r;
    }
    this.codeResults = nextResults;

    const nextRunning: Record<string, boolean> = {};
    for (const blockId of snap.runningBlockIds) {
      nextRunning[blockId] = true;
    }
    this.runningBlocks = nextRunning;
    this.reconcileSelectedTab();
  }

  private applyEvent(msg: FrontendWsOut): void {
    switch (msg.tag) {
      case "chatsStateSnapshot":
        this.applySnapshot(msg.value);
        return;

      case "chatCreated": {
        const filtered = this.tabs.filter((t) => t.tabId !== msg.value.tabId);
        this.tabs = sortTabsByCreatedAt([...filtered, msg.value]);
        this.reconcileSelectedTab();
        return;
      }

      case "chatUpdated": {
        const exists = this.tabs.some((t) => t.tabId === msg.value.tabId);
        const next = exists
          ? this.tabs.map((t) => (t.tabId === msg.value.tabId ? msg.value : t))
          : [...this.tabs, msg.value];
        this.tabs = sortTabsByCreatedAt(next);
        if (msg.value.isPrinting) {
          this.clearFinishedForTab(msg.value.tabId);
        }
        this.reconcileSelectedTab();
        return;
      }

      case "chatRemoved":
        this.tabs = this.tabs.filter((t) => t.tabId !== msg.value.tabId);
        this.reconcileSelectedTab();
        return;

      case "settingsUpdated":
        this.serverConfig = msg.value;
        return;

      case "taskUpdated": {
        this.currentTask = msg.value.currentTask;
        this.queueDepth = msg.value.queueDepth;
        this.tasksCompleted = msg.value.tasksCompleted;
        this.tasksFailed = msg.value.tasksFailed;
        const nextRunning: Record<string, boolean> = {};
        for (const bid of msg.value.runningBlockIds) {
          nextRunning[bid] = true;
        }
        this.runningBlocks = nextRunning;
        return;
      }

      case "logAppended": {
        const next = [...this.logs, msg.value];
        this.logs =
          next.length > MAX_CLIENT_LOGS ? next.slice(next.length - MAX_CLIENT_LOGS) : next;
        return;
      }

      case "codeResultUpdated": {
        const nextRunning = { ...this.runningBlocks };
        delete nextRunning[msg.value.blockId];
        this.runningBlocks = nextRunning;
        const nextHidden = { ...this.hiddenFinishedBlockIds };
        delete nextHidden[msg.value.blockId];
        this.hiddenFinishedBlockIds = nextHidden;
        this.codeResults = { ...this.codeResults, [msg.value.blockId]: msg.value };
        return;
      }

      case "dirsResult":
        if (msg.value.tabId === this.selectedTabId) {
          this.dirSuggestions = msg.value.dirs;
        }
        return;

      case "cwdResult":
        this.cwdError = msg.value.ok ? "" : msg.value.error || "Failed changing directory";
        return;

      case "extractPlan": {
        const selected: Record<string, boolean> = {};
        for (const item of msg.value.items) {
          selected[item.relativePath] = item.action === "CREATE" || item.action === "UPDATE";
        }
        this.extractModal = {
          ...this.extractModal,
          loading: false,
          planned: msg.value.items,
          selected,
        };
        return;
      }

      case "extractApplied":
        this.extractModal = {
          ...this.extractModal,
          applying: false,
          results: msg.value.results,
        };
        return;

      case "exportTabResult": {
        const v = msg.value;
        if (v.ok) {
          this.showExportNotice(true, `Export saved: ${v.filePath ?? "unknown path"}`);
        } else {
          this.showExportNotice(false, `Export failed: ${v.error ?? "unknown error"}`);
        }
        return;
      }
    }
  }

  private send(msg: FrontendWsIn): void {
    if (!this.socket || this.socket.readyState !== WebSocket.OPEN) return;
    this.socket.send(JSON.stringify(msg));
  }

  selectTab(tabId: string): void {
    this.selectedTabId = tabId;
    this.preferredTabId = tabId;
    savePreferredTabId(tabId);
    this.cwdError = "";
    this.dirSuggestions = [];
  }

  listDirs(tabId: string, partial: string): void {
    this.send({ tag: "listDirs", value: { tabId, partial } });
  }

  setCwd(tabId: string, cwd: string): void {
    this.cwdError = "";
    this.dirSuggestions = [];
    this.send({ tag: "setCwd", value: { tabId, cwd } });
  }

  setAutoExecute(tabId: string, autoExecute: boolean): void {
    this.send({ tag: "setAutoExecute", value: { tabId, autoExecute } });
  }

  executeBlock(tabId: string, turnId: string, blockId: string, autoSubmit = false): void {
    this.runningBlocks = { ...this.runningBlocks, [blockId]: true };
    this.send({
      tag: "executeBlock",
      value: {
        tabId,
        turnId,
        blockId,
        autoSubmit,
      },
    });
  }

  writeBlock(tabId: string, blockId: string, path: string, code: string): void {
    this.runningBlocks = { ...this.runningBlocks, [blockId]: true };
    this.send({ tag: "writeBlock", value: { tabId, blockId, path, code } });
  }

  cancelTask(taskId?: number, blockId?: string): void {
    this.send({
      tag: "cancelTask",
      value: {
        ...(taskId !== undefined ? { taskId } : {}),
        ...(blockId !== undefined ? { blockId } : {}),
      },
    });
  }

  editTurn(tabId: string, turnId: string, chatContent: string): void {
    this.send({ tag: "editTurn", value: { tabId, turnId, chatContent } });
  }

  runTurnCommands(tabId: string, turnId: string, selectedBlocks?: SelectedBlockInput[]): void {
    this.send({
      tag: "runTurnCommands",
      value: {
        tabId,
        turnId,
        ...(selectedBlocks && selectedBlocks.length > 0 ? { selectedBlocks } : {}),
      },
    });
  }

  openExtractModal(tabId: string, turnId: string): void {
    const tab = this.tabs.find((t) => t.tabId === tabId);
    if (!tab) throw new Error(`Tab not found: ${tabId}`);
    this.extractModal = {
      open: true,
      tabId,
      cwd: tab.cwd,
      loading: true,
      applying: false,
      planned: [],
      selected: {},
      results: null,
    };
    this.send({ tag: "planExtract", value: { tabId, turnId } });
  }

  toggleExtractItem(relPath: string): void {
    this.extractModal = {
      ...this.extractModal,
      selected: {
        ...this.extractModal.selected,
        [relPath]: !this.extractModal.selected[relPath],
      },
    };
  }

  setExtractAllUpdates(checked: boolean): void {
    const next = { ...this.extractModal.selected };
    for (const item of this.extractModal.planned) {
      if (item.action === "UPDATE") next[item.relativePath] = checked;
    }
    this.extractModal = { ...this.extractModal, selected: next };
  }

  applySelectedExtract(): void {
    const chosen = this.extractModal.planned
      .filter((item) => this.extractModal.selected[item.relativePath])
      .map((item) => ({
        relativePath: item.relativePath,
        content: item.content,
      }));
    if (chosen.length === 0) return;

    this.extractModal = { ...this.extractModal, applying: true };
    this.send({
      tag: "applyExtract",
      value: { tabId: this.extractModal.tabId, items: chosen },
    });
  }

  closeExtractModal(): void {
    this.extractModal = { ...this.extractModal, open: false };
  }

  selectVariant(tabId: string, variantIndex: number): void {
    this.send({ tag: "selectVariant", value: { tabId, variantIndex } });
  }

  sendExecutionResults(tabId: string, results: CodeBlockResultDto[]): void {
    const composite = results
      .map((res) => (res.formattedReply ?? "").trim())
      .filter(Boolean)
      .join("\n\n");
    if (!composite) return;
    this.submitPrompt(tabId, composite);
  }

  private clearFinishedForTab(tabId: string): void {
    const nextHidden = { ...this.hiddenFinishedBlockIds };
    let changed = false;
    for (const r of Object.values(this.codeResults)) {
      if (r.tabId === tabId && !nextHidden[r.blockId]) {
        nextHidden[r.blockId] = true;
        changed = true;
      }
    }
    if (changed) {
      this.hiddenFinishedBlockIds = nextHidden;
    }
  }

  submitPrompt(tabId: string, text: string): void {
    this.clearFinishedForTab(tabId);
    this.send({ tag: "submitPrompt", value: { tabId, text } });
  }

  hasActiveTask(tabId: string): boolean {
    const tab = this.tabs.find((t) => t.tabId === tabId);
    return Boolean(
      (this.currentTask && this.currentTask.tabId === tabId) || (tab && tab.queueDepth > 0),
    );
  }

  enqueuePrompt(tabId: string, text: string): void {
    this.send({ tag: "enqueuePrompt", value: { tabId, text } });
  }

  removeQueuedPrompt(tabId: string, id: string): void {
    this.send({ tag: "removeQueuedPrompt", value: { tabId, id } });
  }

  updateQueuedPrompt(tabId: string, id: string, text: string): void {
    this.send({ tag: "updateQueuedPrompt", value: { tabId, id, text } });
  }

  clearPromptQueue(tabId: string): void {
    this.send({ tag: "clearPromptQueue", value: { tabId } });
  }

  moveQueuedPrompt(tabId: string, id: string, direction: MoveDirection): void {
    this.send({ tag: "moveQueuedPrompt", value: { tabId, id, direction } });
  }

  sendQueuedPromptNow(tabId: string, id?: string): void {
    this.send({ tag: "sendQueuedPromptNow", value: { tabId, id: id ?? "" } });
  }

  setServerConfig(patch: SetServerConfigIn): void {
    this.send({ tag: "setServerConfig", value: patch });
  }

  setChatTimeout(value: SetChatTimeoutIn): void {
    this.send({ tag: "setChatTimeout", value });
  }

  exportTab(tabId: string): void {
    this.send({ tag: "exportTab", value: { tabId } });
  }
}

export const bridge = new BridgeUiStore();
