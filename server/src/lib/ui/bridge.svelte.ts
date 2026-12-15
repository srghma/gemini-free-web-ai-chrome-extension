import type {
  ActiveTaskDto,
  CodeBlockResultDto,
  LogEntryDto,
  LogRotationConfig,
  PlannedWriteItem,
  PromptQueueConfig,
  ServerConfigDto,
  TabSessionDto,
  UiStateSnapshot,
} from "../../../../shared/types";
import { parseMarkdownFiles } from "../../../../shared/mdExtractor";

const SELECTED_TAB_STORAGE_KEY = "gemini_bridge_selected_tab_v1";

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

export interface ExtractModalState {
  open: boolean;
  tabId: string;
  cwd: string;
  loading: boolean;
  applying: boolean;
  planned: PlannedWriteItem[];
  selected: Record<string, boolean>;
  results: Array<{ relativePath: string; ok: boolean; output: string }> | null;
}

class BridgeUiStore {
  connected = $state(false);
  tasksCompleted = $state(0);
  tasksFailed = $state(0);
  queueDepth = $state(0);
  currentTask = $state<ActiveTaskDto | null>(null);
  homeDir = $state("");
  serverConfig = $state<ServerConfigDto>({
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

  private socket: WebSocket | null = null;
  private reconnectTimer: ReturnType<typeof setTimeout> | null = null;
  private reqCounter = 0;

  get selectedTab(): TabSessionDto | null {
    if (this.tabs.length === 0) return null;
    return this.tabs.find((t) => t.tabId === this.selectedTabId) ?? this.tabs[0] ?? null;
  }

  connect(): void {
    if (typeof window === "undefined" || this.socket) return;
    const proto = window.location.protocol === "https:" ? "wss:" : "ws:";
    const wsUrl = `${proto}//${window.location.host}/ui`;

    const ws = new WebSocket(wsUrl);
    this.socket = ws;

    ws.onopen = () => {
      this.connected = true;
      this.send("ui_get_state", {});
    };

    ws.onmessage = (ev: MessageEvent<string>) => {
      try {
        const data = JSON.parse(ev.data) as Record<string, unknown>;
        this.handleMessage(data);
      } catch {
        // Ignore malformed frames
      }
    };

    ws.onclose = () => {
      this.connected = false;
      this.socket = null;
      if (!this.reconnectTimer) {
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
    if (this.reconnectTimer) {
      clearTimeout(this.reconnectTimer);
      this.reconnectTimer = null;
    }
    this.socket?.close();
    this.socket = null;
  }

  private handleMessage(data: Record<string, unknown>): void {
    const event = data.event;

    if (event === "ui_state") {
      const snap = data as unknown as UiStateSnapshot;
      this.tasksCompleted = snap.tasksCompleted;
      this.tasksFailed = snap.tasksFailed;
      this.queueDepth = snap.queueDepth;
      this.currentTask = snap.currentTask;
      this.homeDir = snap.homeDir ?? "";
      if (snap.serverConfig) {
        this.serverConfig = snap.serverConfig;
      }

      this.tabs = snap.tabs;
      this.logs = snap.logs;
      if (this.preferredTabId && snap.tabs.some((t) => t.tabId === this.preferredTabId)) {
        this.selectedTabId = this.preferredTabId;
      } else if (!this.selectedTabId || !snap.tabs.some((t) => t.tabId === this.selectedTabId)) {
        this.selectedTabId = snap.tabs[0]?.tabId ?? "";
      }
      return;
    }

    if (event === "ui_dirs_result") {
      this.dirSuggestions = Array.isArray(data.dirs) ? (data.dirs as string[]) : [];
      return;
    }

    if (event === "ui_cwd_result") {
      this.cwdError = data.ok
        ? ""
        : typeof data.error === "string" && data.error
          ? data.error
          : "Failed changing directory";
      return;
    }

    if (event === "ui_code_block_result") {
      const res = data as unknown as CodeBlockResultDto;
      const nextRunning = { ...this.runningBlocks };
      delete nextRunning[res.blockId];
      this.runningBlocks = nextRunning;
      this.codeResults = { ...this.codeResults, [res.blockId]: res };
      return;
    }

    if (event === "ui_extract_plan") {
      const planned = Array.isArray(data.planned) ? (data.planned as PlannedWriteItem[]) : [];
      const selected: Record<string, boolean> = {};
      for (const item of planned) {
        selected[item.relativePath] = item.action === "CREATE" || item.action === "UPDATE";
      }
      this.extractModal = {
        ...this.extractModal,
        cwd: typeof data.cwd === "string" ? data.cwd : "",
        loading: false,
        planned,
        selected,
      };
      return;
    }

    if (event === "ui_extract_applied") {
      const results = Array.isArray(data.results)
        ? (data.results as Array<{
            relativePath: string;
            ok: boolean;
            output: string;
          }>)
        : [];
      this.extractModal = {
        ...this.extractModal,
        applying: false,
        results,
      };
    }
  }

  private send(event: string, payload: Record<string, unknown>): void {
    if (!this.socket || this.socket.readyState !== WebSocket.OPEN) return;
    this.reqCounter += 1;
    this.socket.send(JSON.stringify({ event, reqId: `r_${this.reqCounter}`, ...payload }));
  }

  selectTab(tabId: string): void {
    this.selectedTabId = tabId;
    this.preferredTabId = tabId;
    savePreferredTabId(tabId);
    this.cwdError = "";
    this.dirSuggestions = [];
  }

  listDirs(tabId: string, partial: string): void {
    this.send("ui_list_dirs", { tabId, partial });
  }

  setCwd(tabId: string, cwd: string): void {
    this.cwdError = "";
    this.dirSuggestions = [];
    this.send("ui_set_cwd", { tabId, cwd });
  }

  setAutoExecute(tabId: string, autoExecute: boolean): void {
    this.send("ui_set_auto_execute", { tabId, autoExecute });
  }

  executeBlock(
    tabId: string,
    blockId: string,
    lang: string,
    code: string,
    autoSubmit = false,
  ): void {
    this.runningBlocks = { ...this.runningBlocks, [blockId]: true };
    this.send("ui_execute_block", { tabId, blockId, lang, code, autoSubmit });
  }

  writeBlock(tabId: string, blockId: string, path: string, code: string): void {
    this.runningBlocks = { ...this.runningBlocks, [blockId]: true };
    this.send("ui_write_block", { tabId, blockId, path, code });
  }

  editTurn(tabId: string, turnId: string, chatContent: string): void {
    this.send("ui_edit_turn", { tabId, turnId, chatContent });
  }

  runTurnCommands(
    tabId: string,
    turnId: string,
    selectedBlocks?: Array<{ blockId: string; lang: string; code: string }>,
  ): void {
    this.send("ui_run_turn_commands", {
      tabId,
      turnId,
      ...(selectedBlocks && selectedBlocks.length > 0 ? { selectedBlocks } : {}),
    });
  }

  openExtractModal(tabId: string, rawMarkdown: string): void {
    const blocks = parseMarkdownFiles(rawMarkdown);
    this.extractModal = {
      open: true,
      tabId,
      cwd: this.selectedTab?.cwd ?? "",
      loading: blocks.length > 0,
      applying: false,
      planned: [],
      selected: {},
      results: null,
    };
    if (blocks.length > 0) {
      this.send("ui_plan_extract", {
        tabId,
        items: blocks.map((b) => ({
          relativePath: b.relativePath,
          content: b.content,
        })),
      });
    }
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
    this.send("ui_apply_extract", {
      tabId: this.extractModal.tabId,
      items: chosen,
    });
  }

  closeExtractModal(): void {
    this.extractModal = { ...this.extractModal, open: false };
  }

  selectVariant(tabId: string, variantIndex: number): void {
    this.send("ui_select_variant", { tabId, variantIndex });
  }

  sendExecutionResults(tabId: string, results: CodeBlockResultDto[]): void {
    const composite = results
      .map((res) => (res.formattedReply ?? "").trim())
      .filter(Boolean)
      .join("\n\n");
    if (!composite) return;
    this.submitPrompt(tabId, composite);
  }

  submitPrompt(tabId: string, text: string): void {
    this.send("ui_submit_prompt", { tabId, text });
  }

  hasActiveTask(tabId: string): boolean {
    const tab = this.tabs.find((t) => t.tabId === tabId);
    return Boolean(
      (this.currentTask && this.currentTask.tabId === tabId) || (tab && tab.queueDepth > 0),
    );
  }

  enqueuePrompt(tabId: string, text: string): void {
    this.send("ui_enqueue_prompt", { tabId, text });
  }

  removeQueuedPrompt(tabId: string, id: string): void {
    this.send("ui_remove_queued_prompt", { tabId, id });
  }

  updateQueuedPrompt(tabId: string, id: string, text: string): void {
    this.send("ui_update_queued_prompt", { tabId, id, text });
  }

  clearPromptQueue(tabId: string): void {
    this.send("ui_clear_prompt_queue", { tabId });
  }

  moveQueuedPrompt(tabId: string, id: string, direction: "up" | "down"): void {
    this.send("ui_move_queued_prompt", { tabId, id, direction });
  }

  sendQueuedPromptNow(tabId: string, id?: string): void {
    this.send("ui_send_queued_prompt_now", id ? { tabId, id } : { tabId });
  }

  setServerConfig(patch: {
    promptQueue?: Partial<PromptQueueConfig>;
    logRotation?: Partial<LogRotationConfig>;
  }): void {
    this.send("ui_set_server_config", patch);
  }

  exportTab(tabId: string): void {
    this.send("ui_export_tab", { tabId });
  }
}

export const bridge = new BridgeUiStore();
