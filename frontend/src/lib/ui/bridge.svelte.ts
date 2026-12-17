import type { ApplyExtractIn } from "../../../../shared/frontend/apply_extract/in";
import type {
  ApplyExtractOut,
  ExtractApplyResultItem,
} from "../../../../shared/frontend/apply_extract/out";
import type { CancelTaskIn } from "../../../../shared/frontend/cancel_task/in";
import type { CancelTaskOut } from "../../../../shared/frontend/cancel_task/out";
import type { ClearPromptQueueIn } from "../../../../shared/frontend/clear_prompt_queue/in";
import type { EditTurnIn } from "../../../../shared/frontend/edit_turn/in";
import type { EnqueuePromptIn } from "../../../../shared/frontend/enqueue_prompt/in";
import type { ExecuteBlockIn } from "../../../../shared/frontend/execute_block/in";
import type { ExportTabIn } from "../../../../shared/frontend/export_tab/in";
import type {
  ActiveTaskDto,
  CodeBlockResultDto,
  GetStateOut,
  LogEntryDto,
  ServerConfigDto,
  TabSessionDto,
} from "../../../../shared/frontend/get_state/out";
import type { ListDirsIn } from "../../../../shared/frontend/list_dirs/in";
import type { ListDirsOut } from "../../../../shared/frontend/list_dirs/out";
import type {
  MoveDirection,
  MoveQueuedPromptIn,
} from "../../../../shared/frontend/move_queued_prompt/in";
import type { PlanExtractIn } from "../../../../shared/frontend/plan_extract/in";
import type {
  PlanExtractOut,
  PlannedWriteItem,
} from "../../../../shared/frontend/plan_extract/out";
import type { RemoveQueuedPromptIn } from "../../../../shared/frontend/remove_queued_prompt/in";
import type {
  RunTurnCommandsIn,
  SelectedBlockInput,
} from "../../../../shared/frontend/run_turn_commands/in";
import type { SelectVariantIn } from "../../../../shared/frontend/select_variant/in";
import type { SendQueuedPromptNowIn } from "../../../../shared/frontend/send_queued_prompt_now/in";
import type { SetAutoExecuteIn } from "../../../../shared/frontend/set_auto_execute/in";
import type { SetCwdIn } from "../../../../shared/frontend/set_cwd/in";
import type { SetCwdOut } from "../../../../shared/frontend/set_cwd/out";
import type { SetServerConfigIn } from "../../../../shared/frontend/set_server_config/in";
import type { SubmitPromptIn } from "../../../../shared/frontend/submit_prompt/in";
import type { UpdateQueuedPromptIn } from "../../../../shared/frontend/update_queued_prompt/in";
import type { WriteBlockIn } from "../../../../shared/frontend/write_block/in";
import { parseMarkdownFiles } from "../shared/mdExtractor";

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
    stopOnError: true,
    maxRpm: 15,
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

  private stateVersion = 0;
  private polling = false;
  private pollAbort: AbortController | null = null;
  private reconnectTimer: ReturnType<typeof setTimeout> | null = null;

  get selectedTab(): TabSessionDto | null {
    if (this.tabs.length === 0) return null;
    return this.tabs.find((t) => t.tabId === this.selectedTabId) ?? this.tabs[0] ?? null;
  }

  connect(): void {
    if (typeof window === "undefined" || this.polling) return;
    this.polling = true;
    this.stateVersion = 0;
    void this.pollLoop();
  }

  disconnect(): void {
    this.polling = false;
    if (this.reconnectTimer) {
      clearTimeout(this.reconnectTimer);
      this.reconnectTimer = null;
    }
    this.pollAbort?.abort();
    this.pollAbort = null;
    this.connected = false;
  }

  private async pollLoop(): Promise<void> {
    while (this.polling) {
      const ac = new AbortController();
      this.pollAbort = ac;
      try {
        const res = await fetch(`/api/state?since=${this.stateVersion}`, {
          signal: ac.signal,
          cache: "no-store",
        });
        if (!res.ok) {
          throw new Error(`HTTP ${res.status}`);
        }
        const snap = (await res.json()) as GetStateOut;
        this.connected = true;
        this.applyState(snap);
      } catch {
        if (ac.signal.aborted && !this.polling) break;
        this.connected = false;
        await new Promise<void>((resolve) => {
          this.reconnectTimer = setTimeout(() => {
            this.reconnectTimer = null;
            resolve();
          }, 1500);
        });
      } finally {
        if (this.pollAbort === ac) {
          this.pollAbort = null;
        }
      }
    }
  }

  private applyState(snap: GetStateOut): void {
    this.stateVersion = snap.version;
    this.tasksCompleted = snap.tasksCompleted;
    this.tasksFailed = snap.tasksFailed;
    this.queueDepth = snap.queueDepth;
    this.currentTask = snap.currentTask;
    this.homeDir = snap.homeDir ?? "";
    this.serverConfig = snap.serverConfig;

    this.tabs = snap.tabs;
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

    if (this.preferredTabId && snap.tabs.some((t) => t.tabId === this.preferredTabId)) {
      this.selectedTabId = this.preferredTabId;
    } else if (!this.selectedTabId || !snap.tabs.some((t) => t.tabId === this.selectedTabId)) {
      this.selectedTabId = snap.tabs[0]?.tabId ?? "";
    }
  }

  private async postJson<TIn, TOut = unknown>(path: string, body: TIn): Promise<TOut | null> {
    try {
      const res = await fetch(path, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify(body),
      });
      if (!res.ok) return null;
      return (await res.json()) as TOut;
    } catch {
      return null;
    }
  }

  selectTab(tabId: string): void {
    this.selectedTabId = tabId;
    this.preferredTabId = tabId;
    savePreferredTabId(tabId);
    this.cwdError = "";
    this.dirSuggestions = [];
  }

  async listDirs(tabId: string, partial: string): Promise<void> {
    const out = await this.postJson<ListDirsIn, ListDirsOut>("/api/fs/list-dirs", {
      tabId,
      partial,
    });
    if (out && out.tabId === tabId) {
      this.dirSuggestions = out.dirs;
    }
  }

  async setCwd(tabId: string, cwd: string): Promise<void> {
    this.cwdError = "";
    this.dirSuggestions = [];
    const out = await this.postJson<SetCwdIn, SetCwdOut>("/api/tabs/set-cwd", { tabId, cwd });
    if (out && !out.ok) {
      this.cwdError = out.error || "Failed changing directory";
    }
  }

  setAutoExecute(tabId: string, autoExecute: boolean): void {
    void this.postJson<SetAutoExecuteIn>("/api/tabs/set-auto-execute", { tabId, autoExecute });
  }

  executeBlock(
    tabId: string,
    blockId: string,
    lang: string,
    code: string,
    autoSubmit = false,
  ): void {
    this.runningBlocks = { ...this.runningBlocks, [blockId]: true };
    void this.postJson<ExecuteBlockIn>("/api/tabs/execute-block", {
      tabId,
      blockId,
      lang,
      code,
      autoSubmit,
    });
  }

  writeBlock(tabId: string, blockId: string, path: string, code: string): void {
    this.runningBlocks = { ...this.runningBlocks, [blockId]: true };
    void this.postJson<WriteBlockIn>("/api/tabs/write-block", { tabId, blockId, path, code });
  }

  cancelTask(taskId?: number, blockId?: string): void {
    const body: CancelTaskIn = {
      ...(taskId !== undefined ? { taskId } : {}),
      ...(blockId !== undefined ? { blockId } : {}),
    };
    void this.postJson<CancelTaskIn, CancelTaskOut>("/api/tasks/cancel", body);
  }

  editTurn(tabId: string, turnId: string, chatContent: string): void {
    void this.postJson<EditTurnIn>("/api/tabs/edit-turn", { tabId, turnId, chatContent });
  }

  runTurnCommands(tabId: string, turnId: string, selectedBlocks?: SelectedBlockInput[]): void {
    void this.postJson<RunTurnCommandsIn>("/api/tabs/run-turn-commands", {
      tabId,
      turnId,
      ...(selectedBlocks && selectedBlocks.length > 0 ? { selectedBlocks } : {}),
    });
  }

  async openExtractModal(tabId: string, rawMarkdown: string): Promise<void> {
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
      const out = await this.postJson<PlanExtractIn, PlanExtractOut>("/api/fs/plan-extract", {
        tabId,
        items: blocks.map((b) => ({
          relativePath: b.relativePath,
          content: b.content,
        })),
      });
      if (out) {
        const selected: Record<string, boolean> = {};
        for (const item of out.items) {
          selected[item.relativePath] = item.action === "CREATE" || item.action === "UPDATE";
        }
        this.extractModal = {
          ...this.extractModal,
          loading: false,
          planned: out.items,
          selected,
        };
      } else {
        this.extractModal = { ...this.extractModal, loading: false };
      }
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

  async applySelectedExtract(): Promise<void> {
    const chosen = this.extractModal.planned
      .filter((item) => this.extractModal.selected[item.relativePath])
      .map((item) => ({
        relativePath: item.relativePath,
        content: item.content,
      }));
    if (chosen.length === 0) return;

    this.extractModal = { ...this.extractModal, applying: true };
    const out = await this.postJson<ApplyExtractIn, ApplyExtractOut>("/api/fs/apply-extract", {
      tabId: this.extractModal.tabId,
      items: chosen,
    });
    this.extractModal = {
      ...this.extractModal,
      applying: false,
      results: out?.results ?? [],
    };
  }

  closeExtractModal(): void {
    this.extractModal = { ...this.extractModal, open: false };
  }

  selectVariant(tabId: string, variantIndex: number): void {
    void this.postJson<SelectVariantIn>("/api/tabs/select-variant", { tabId, variantIndex });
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
    void this.postJson<SubmitPromptIn>("/api/tabs/submit-prompt", { tabId, text });
  }

  hasActiveTask(tabId: string): boolean {
    const tab = this.tabs.find((t) => t.tabId === tabId);
    return Boolean(
      (this.currentTask && this.currentTask.tabId === tabId) || (tab && tab.queueDepth > 0),
    );
  }

  enqueuePrompt(tabId: string, text: string): void {
    void this.postJson<EnqueuePromptIn>("/api/prompt-queue/enqueue", { tabId, text });
  }

  removeQueuedPrompt(tabId: string, id: string): void {
    void this.postJson<RemoveQueuedPromptIn>("/api/prompt-queue/remove", { tabId, id });
  }

  updateQueuedPrompt(tabId: string, id: string, text: string): void {
    void this.postJson<UpdateQueuedPromptIn>("/api/prompt-queue/update", { tabId, id, text });
  }

  clearPromptQueue(tabId: string): void {
    void this.postJson<ClearPromptQueueIn>("/api/prompt-queue/clear", { tabId });
  }

  moveQueuedPrompt(tabId: string, id: string, direction: MoveDirection): void {
    void this.postJson<MoveQueuedPromptIn>("/api/prompt-queue/move", { tabId, id, direction });
  }

  sendQueuedPromptNow(tabId: string, id?: string): void {
    void this.postJson<SendQueuedPromptNowIn>("/api/prompt-queue/send-now", {
      tabId,
      id: id ?? "",
    });
  }

  setServerConfig(patch: SetServerConfigIn): void {
    void this.postJson<SetServerConfigIn>("/api/config", patch);
  }

  exportTab(tabId: string): void {
    void this.postJson<ExportTabIn>("/api/tabs/export", { tabId });
  }
}

export const bridge = new BridgeUiStore();
