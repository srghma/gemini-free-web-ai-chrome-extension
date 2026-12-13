export type SupportedExecLang = "python" | "bash" | "bun" | "node";
export type AllExecLang = SupportedExecLang;

export interface ExtractedCodeBlock {
  language: string;
  code: string;
}

export interface ExtractedTurn {
  id: string;
  type: "user" | "ai_thinking" | "ai_chat" | "ai_both";
  status: "streaming" | "completed";
  userContent?: string;
  thinkingContent?: string;
  chatContent?: string;
  codeBlocks: ExtractedCodeBlock[];
}

export interface PreferenceOption {
  index: number;
  side: "left" | "right";
  text: string;
}

export interface PreferenceVoteData {
  question: string;
  options: PreferenceOption[];
  hasSubmitButton: boolean;
  isSubmitDisabled: boolean;
}

export interface ParsedCommand {
  lang: "python" | "bash" | "bun" | "node" | "cd" | "write_file" | "delete_file";
  timeout: string;
  code: string;
  rawTrigger: string;
  path: string;
}

export interface QueuedPromptItem {
  id: string;
  text: string;
  createdAt: string;
}

export interface PromptQueueConfig {
  autoSend: boolean;
  onlyIfNoCommands: boolean;
  combineAll: boolean;
  delayMs: number;
  pauseOnError: boolean;
}

export interface LogRotationConfig {
  maxLines: number;
  maxChars: number;
  maxBackups: number;
}

export interface ServerConfigDto {
  promptQueue: PromptQueueConfig;
  logRotation: LogRotationConfig;
}

export interface TabSessionDto {
  tabId: string;
  provider?: string;
  title: string;
  isPrinting: boolean;
  buttonLabel: string;
  promptText: string;
  cwd: string;
  autoExecute: boolean;
  lastSeen: string;
  turns: ExtractedTurn[];
  pendingVariantChoice: PreferenceVoteData | null;
  tasksCompleted: number;
  tasksFailed: number;
  queueDepth: number;
  promptQueue: QueuedPromptItem[];
}

export interface LogEntryDto {
  ts: string;
  level: "info" | "success" | "warn" | "error";
  message: string;
}

export interface ActiveTaskDto {
  tabId: string;
  lang: string;
  timeout: number;
  start: number;
  idx: number;
  total: number;
  tail: string[];
}

export interface UiStateSnapshot {
  event: "ui_state";
  tasksCompleted: number;
  tasksFailed: number;
  queueDepth: number;
  currentTask: ActiveTaskDto | null;
  homeDir?: string;
  serverConfig?: ServerConfigDto;

  tabs: TabSessionDto[];
  logs: LogEntryDto[];
}

export interface CodeBlockResultDto {
  command: "code_block_result";
  tabId: string;
  blockId: string;
  action: "execute" | "write";
  ok: boolean;
  exitCode: number;
  timedOut: boolean;
  output: string;
  lang: string;
  path: string;
  formattedReply?: string;
}

export interface PlannedWriteItem {
  relativePath: string;
  fullPath: string;
  content: string;
  normalizedNewContent: string;
  existingContent: string;
  action: "CREATE" | "UPDATE" | "UNCHANGED" | "ERROR";
  sizeBytes: number;
}
