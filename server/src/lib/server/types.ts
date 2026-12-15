import type { ServerWebSocket } from "bun";
import type {
  ActiveTaskDto,
  ExtractedTurn,
  LogEntryDto,
  PreferenceVoteData,
  QueuedPromptItem,
  TabSessionDto,
} from "../../../../shared/types";

export interface ExecutionResult {
  output: string;
  timedOut: boolean;
  exitCode: number;
}

export interface TabSession {
  tabId: string;
  provider: string;
  title: string;
  isPrinting: boolean;
  buttonLabel: string;
  promptText: string;
  cwd: string;
  autoExecute: boolean;
  lastSeen: string;
  turns: ExtractedTurn[];
  preferenceVote: PreferenceVoteData | null;
  pendingVariantChoice: PreferenceVoteData | null;
  handledTurnIds: Set<string>;
  editedTurnIds: Set<string>;
  handledVoteKeys: Set<string>;
  tasksCompleted: number;
  tasksFailed: number;
  promptQueue: QueuedPromptItem[];
  lastCommandFailed: boolean;
}

export interface WsClientData {
  kind: "extension" | "ui";
  tabId?: string;
}

export type BridgeSocket = ServerWebSocket<WsClientData>;

export interface CommandBatch {
  tabId: string;
  commands: import("../../../../shared/types").ParsedCommand[];
  autoSubmit: boolean;
  blockId?: string;
  action: "execute" | "write";
}

export interface BridgeState {
  tabs: Map<string, TabSession>;
  extSockets: Map<string, BridgeSocket>;
  uiSockets: Set<BridgeSocket>;
  logs: LogEntryDto[];
  tasksCompleted: number;
  tasksFailed: number;
  currentTask: ActiveTaskDto | null;
}

export type { TabSessionDto };
