export interface AccumulatedToolCall {
  readonly id: string;
  readonly type: "function";
  readonly function: {
    readonly name: string;
    readonly arguments: string;
  };
}

export type ToolAccState = ReadonlyMap<number, AccumulatedToolCall>;

export const EMPTY_TOOL_ACC: ToolAccState = new Map();

function mergeFunctionDelta(
  prev: AccumulatedToolCall,
  fnObj: Record<string, unknown>,
  nextId?: string
): AccumulatedToolCall {
  const nameDelta = typeof fnObj.name === "string" && fnObj.name ? fnObj.name : "";
  const argDelta = typeof fnObj.arguments === "string" ? fnObj.arguments : "";
  return {
    id: nextId || prev.id,
    type: "function",
    function: {
      name: prev.function.name || nameDelta,
      arguments: prev.function.arguments + argDelta,
    },
  };
}

function emptyCall(id: string): AccumulatedToolCall {
  return { id, type: "function", function: { name: "", arguments: "" } };
}

export function applyToolDelta(state: ToolAccState, delta: Record<string, unknown>): ToolAccState {
  let next: Map<number, AccumulatedToolCall> | null = null;
  const ensureMutable = (): Map<number, AccumulatedToolCall> => {
    if (!next) next = new Map(state);
    return next;
  };

  const tcList = delta.tool_calls;
  if (Array.isArray(tcList)) {
    for (const raw of tcList) {
      if (!raw || typeof raw !== "object") continue;
      const item = raw as Record<string, unknown>;
      const idx = typeof item.index === "number" ? item.index : 0;
      const current = (next ?? state).get(idx) ?? emptyCall("");
      const nextId = typeof item.id === "string" && item.id ? item.id : undefined;
      const fn = item.function;
      const fnObj = fn && typeof fn === "object" ? (fn as Record<string, unknown>) : {};
      ensureMutable().set(idx, mergeFunctionDelta(current, fnObj, nextId));
    }
  }

  const legacy = delta.function_call;
  if (legacy && typeof legacy === "object") {
    const fnObj = legacy as Record<string, unknown>;
    const current = (next ?? state).get(0) ?? emptyCall("call_0");
    ensureMutable().set(0, mergeFunctionDelta(current, fnObj));
  }

  return next ?? state;
}

export function formatToolAccFence(state: ToolAccState, hasPrecedingText: boolean): string {
  if (state.size === 0) return "";
  const calls = Array.from(state.entries())
    .sort(([a], [b]) => a - b)
    .map(([, v]) => v);
  const block = `\`\`\`tool_calls\n${JSON.stringify(calls)}\n\`\`\``;
  return hasPrecedingText ? `\n\n${block}` : block;
}

export class OpenAiSseToolCallAccumulator {
  private state: ToolAccState = EMPTY_TOOL_ACC;

  feedDelta(delta: Record<string, unknown>): void {
    this.state = applyToolDelta(this.state, delta);
  }

  hasCalls(): boolean {
    return this.state.size > 0;
  }

  formatFence(hasPrecedingText: boolean): string {
    return formatToolAccFence(this.state, hasPrecedingText);
  }
}
