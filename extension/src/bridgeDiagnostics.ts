import type { ProviderId } from "./types";

export type BridgeTransport = "xhr" | "fetch";

export interface BridgeDebugState {
  provider: ProviderId | null;
  transport: BridgeTransport | null;
  lastUrl: string;
  lastRequestPayload: unknown;
  lastResponseLength: number;
  lastResponseTail: string;
  lastFullResponse: string;
  lastError: string | null;
}

type DiagnosticEvent = {
  time: string;
  type: string;
  detail: unknown;
};

type GenerationRecord = {
  startedAt: string;
  endedAt: string | null;
  provider: ProviderId | null;
  model: string | null;
  transport: BridgeTransport | null;
  url: string;
  requestPayload: unknown;
  responseLength: number | null;
  response: string | null;
  error: string | null;
};

interface BridgeDiagnosticsApi {
  dump(): string;
  clear(): void;
  readonly maxGenerations: number;
  readonly maxEvents: number;
}

interface BridgeWindow extends Window {
  __bridgeDebug: BridgeDebugState;
  __geminiBridgeDiagnostics: BridgeDiagnosticsApi;
  dumpBridgeDiagnostics: () => string;
}

const MAX_GENERATION_RECORDS = 8;
const MAX_DIAGNOSTIC_EVENTS = 40;
const MAX_RESPONSE_LENGTH = 80000;
const SNAPSHOT_BUDGET = 50000;
const PROVIDERS: readonly ProviderId[] = ["aistudio", "chatgpt", "deepseek", "kimi", "qwen"];

function boundedText(value: string, limit: number): string {
  if (value.length <= limit) return value;
  const headLength = Math.floor(limit / 8);
  const tailLength = limit - headLength;
  return `${value.slice(0, headLength)}\n… [${value.length - limit} chars omitted] …\n${value.slice(-tailLength)}`;
}

function snapshot(
  value: unknown,
  depth: number,
  seen: WeakSet<object>,
  budget: { remaining: number }
): unknown {
  if (typeof value === "string") {
    if (budget.remaining <= 0) return "[diagnostic size limit reached]";
    const bounded = boundedText(value, Math.min(12000, budget.remaining));
    budget.remaining -= bounded.length;
    return bounded;
  }
  if (value === null || typeof value !== "object") return value;
  if (depth >= 8) return "[max depth]";
  if (seen.has(value)) return "[circular]";
  seen.add(value);

  if (Array.isArray(value)) {
    return value.slice(0, 30).map((item) => snapshot(item, depth + 1, seen, budget));
  }

  const output: Record<string, unknown> = {};
  for (const [key, child] of Object.entries(value).slice(0, 40)) {
    if (
      typeof child === "string" &&
      /(base64|dataurl|^data$|image|attachment)/i.test(key) &&
      child.length > 1000
    ) {
      output[key] = `[omitted ${child.length} chars]`;
    } else {
      output[key] = snapshot(child, depth + 1, seen, budget);
    }
  }
  return output;
}

function safeSnapshot(value: unknown): unknown {
  return snapshot(value, 0, new WeakSet<object>(), { remaining: SNAPSHOT_BUDGET });
}

function asProviderId(value: unknown): ProviderId | null {
  if (typeof value !== "string") return null;
  if (!PROVIDERS.includes(value as ProviderId)) return null;
  return value as ProviderId;
}

function emptyGenerationRecord(
  debugState: BridgeDebugState,
  detail: Record<string, unknown>
): GenerationRecord {
  let model: string | null = null;
  if (typeof detail.model === "string") model = detail.model;

  return {
    startedAt: new Date().toISOString(),
    endedAt: null,
    provider: asProviderId(detail.provider),
    model,
    transport: debugState.transport,
    url: debugState.lastUrl,
    requestPayload: safeSnapshot(detail.payload),
    responseLength: null,
    response: null,
    error: null,
  };
}

export function createBridgeDiagnostics(win: Window): {
  debugState: BridgeDebugState;
  record(type: string, detail: unknown): void;
} {
  const bridgeWindow = win as BridgeWindow;
  const debugState: BridgeDebugState = {
    provider: null,
    transport: null,
    lastUrl: "",
    lastRequestPayload: null,
    lastResponseLength: 0,
    lastResponseTail: "",
    lastFullResponse: "",
    lastError: null,
  };
  const events: DiagnosticEvent[] = [];
  const generations: GenerationRecord[] = [];
  let activeGeneration: GenerationRecord | null = null;

  function rememberEvent(type: string, detail: unknown): void {
    events.push({
      time: new Date().toISOString(),
      type,
      detail: safeSnapshot(detail),
    });
    if (events.length > MAX_DIAGNOSTIC_EVENTS) events.shift();
  }

  function dump(): string {
    return JSON.stringify(
      {
        url: location.href,
        dumpedAt: new Date().toISOString(),
        bridgeDebug: safeSnapshot(debugState),
        generations,
        events,
      },
      null,
      2
    );
  }

  function clear(): void {
    events.length = 0;
    generations.length = 0;
    activeGeneration = null;
  }

  const api: BridgeDiagnosticsApi = {
    dump,
    clear,
    maxGenerations: MAX_GENERATION_RECORDS,
    maxEvents: MAX_DIAGNOSTIC_EVENTS,
  };
  bridgeWindow.__bridgeDebug = debugState;
  bridgeWindow.__geminiBridgeDiagnostics = api;
  bridgeWindow.dumpBridgeDiagnostics = dump;

  function record(type: string, detail: unknown): void {
    if (type === "bridge_generation_end" && detail !== null && typeof detail === "object") {
      const d = detail as Record<string, unknown>;
      let response = "";
      if (typeof d.fullResponse === "string") response = d.fullResponse;
      rememberEvent(type, {
        provider: d.provider,
        model: d.model,
        responseLength: response.length,
        responseTail: response.slice(-6000),
      });
    } else {
      rememberEvent(type, detail);
    }

    if (type === "bridge_generation_start" && detail !== null && typeof detail === "object") {
      const entry = emptyGenerationRecord(debugState, detail as Record<string, unknown>);
      generations.push(entry);
      if (generations.length > MAX_GENERATION_RECORDS) generations.shift();
      activeGeneration = entry;
      return;
    }

    if (type === "bridge_generation_end" && detail !== null && typeof detail === "object") {
      const d = detail as Record<string, unknown>;
      if (activeGeneration !== null) {
        activeGeneration.endedAt = new Date().toISOString();
        if (typeof d.fullResponse === "string") {
          activeGeneration.responseLength = d.fullResponse.length;
          activeGeneration.response = boundedText(d.fullResponse, MAX_RESPONSE_LENGTH);
        }
      }
      activeGeneration = null;
      return;
    }

    if (type === "bridge_generation_error" && activeGeneration !== null) {
      activeGeneration.endedAt = new Date().toISOString();
      activeGeneration.error = JSON.stringify(safeSnapshot(detail));
      activeGeneration = null;
    }
  }

  const eventNames = [
    "bridge_generation_start",
    "bridge_generation_end",
    "bridge_generation_error",
    "bridge_diagnostic",
  ];
  for (const eventName of eventNames) {
    win.addEventListener(eventName, (event: Event) => {
      let detail = (event as CustomEvent<unknown>).detail;
      if (eventName === "bridge_diagnostic" && typeof detail === "string") {
        const rawDetail = detail;
        try {
          detail = JSON.parse(rawDetail) as unknown;
        } catch (error) {
          detail = { parseError: String(error), raw: rawDetail.slice(0, 2000) };
        }
      }
      record(eventName, detail);
    });
  }

  return { debugState, record };
}
