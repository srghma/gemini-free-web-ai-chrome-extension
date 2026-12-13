import type { Option } from "../../core/types";

export interface ToolCallFunction {
  name: string;
  arguments: string;
}

export interface ToolCall {
  id: string;
  type: "function";
  function: ToolCallFunction;
}

export interface ParsedToolCalls {
  /** Text with the tool-call block removed (leading/trailing whitespace trimmed). */
  content: string;
  /** `Option_none` when the reply contains no tool-call block. */
  toolCalls: Option<readonly ToolCall[]>;
}

export interface NormalizedToolSpec {
  name: string;
  description: string;
  parameters: unknown;
}
