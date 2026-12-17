export type {
  PreferenceOption,
  PreferenceSide,
  PreferenceVoteData,
} from "../../../../shared/common/preference_vote/types";
export type {
  ExtractedCodeBlock,
  ExtractedTurn,
  TurnStatus,
  TurnType,
} from "../../../../shared/common/turn/types";
export type {
  ActiveTaskDto,
  CodeBlockAction,
  CodeBlockResultDto,
  GetStateOut,
  LogEntryDto,
  LogLevel,
  LogRotationConfig,
  PromptQueueConfig,
  QueuedPromptItem,
  ServerConfigDto,
  TabSessionDto,
} from "../../../../shared/frontend/get_state/out";

export type SupportedExecLang = "python" | "bash" | "bun" | "node";
export type AllExecLang = SupportedExecLang;

export interface ParsedCommand {
  lang: "python" | "bash" | "bun" | "node" | "cd" | "write_file" | "delete_file";
  timeout: string;
  code: string;
  rawTrigger: string;
  path: string;
}
