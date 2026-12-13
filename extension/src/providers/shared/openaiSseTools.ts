interface AccumulatedToolCall {
  id: string;
  type: "function";
  function: {
    name: string;
    arguments: string;
  };
}

export class OpenAiSseToolCallAccumulator {
  private readonly byIndex = new Map<number, AccumulatedToolCall>();

  feedDelta(delta: Record<string, unknown>): void {
    const tcList = delta.tool_calls;
    if (Array.isArray(tcList)) {
      for (const raw of tcList) {
        if (!raw || typeof raw !== "object") continue;
        const item = raw as Record<string, unknown>;
        const idx = typeof item.index === "number" ? item.index : 0;
        const existing = this.byIndex.get(idx) ?? {
          id: "",
          type: "function" as const,
          function: { name: "", arguments: "" },
        };
        if (typeof item.id === "string" && item.id) existing.id = item.id;
        const fn = item.function;
        if (fn && typeof fn === "object") {
          const fnObj = fn as Record<string, unknown>;
          if (typeof fnObj.name === "string" && fnObj.name) {
            existing.function.name = existing.function.name || fnObj.name;
          }
          if (typeof fnObj.arguments === "string") {
            existing.function.arguments += fnObj.arguments;
          }
        }
        this.byIndex.set(idx, existing);
      }
    }

    const legacy = delta.function_call;
    if (legacy && typeof legacy === "object") {
      const fnObj = legacy as Record<string, unknown>;
      const existing = this.byIndex.get(0) ?? {
        id: "call_0",
        type: "function" as const,
        function: { name: "", arguments: "" },
      };
      if (typeof fnObj.name === "string" && fnObj.name) {
        existing.function.name = existing.function.name || fnObj.name;
      }
      if (typeof fnObj.arguments === "string") {
        existing.function.arguments += fnObj.arguments;
      }
      this.byIndex.set(0, existing);
    }
  }

  hasCalls(): boolean {
    return this.byIndex.size > 0;
  }

  formatFence(hasPrecedingText: boolean): string {
    if (this.byIndex.size === 0) return "";
    const calls = Array.from(this.byIndex.entries())
      .sort(([a], [b]) => a - b)
      .map(([, v]) => v);
    const block = `\`\`\`tool_calls\n${JSON.stringify(calls)}\n\`\`\``;
    return hasPrecedingText ? `\n\n${block}` : block;
  }
}
