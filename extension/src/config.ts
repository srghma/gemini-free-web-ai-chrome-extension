export const CONFIG = Object.freeze({
  wsUrl: "ws://localhost:5173/ws",
  turnSettledMs: 1200,
});

// Runtime-overridable settings. Persisted in localStorage so they survive
// rebuilds / page reloads. Override from the page console:
//
//   __bridgeConfig.setDeepseekContinueDelayMs(5000)
//
// (or directly: localStorage.setItem("bridge.deepseekContinueDelayMs", "5000")).
const LS_DEEPSEEK_CONTINUE_DELAY = "bridge.deepseekContinueDelayMs";
const DEFAULT_DEEPSEEK_CONTINUE_DELAY_MS = 3000;

const readDelayFromStorage = (): number | null => {
  try {
    const raw = localStorage.getItem(LS_DEEPSEEK_CONTINUE_DELAY);
    if (raw === null) return null;
    const n = Number.parseInt(raw, 10);
    return Number.isFinite(n) && n >= 0 ? n : null;
  } catch {
    return null;
  }
};

let deepseekContinueDelayMs = readDelayFromStorage() ?? DEFAULT_DEEPSEEK_CONTINUE_DELAY_MS;

export const getDeepseekContinueDelayMs = (): number => deepseekContinueDelayMs;

export const setDeepseekContinueDelayMs = (ms: number): void => {
  if (!Number.isFinite(ms) || ms < 0) {
    throw new Error(`setDeepseekContinueDelayMs: invalid delay ${ms}`);
  }
  deepseekContinueDelayMs = ms;
  try {
    localStorage.setItem(LS_DEEPSEEK_CONTINUE_DELAY, String(ms));
  } catch {
    // localStorage may be unavailable (sandboxed iframe); in-memory value still applies.
  }
};

if (typeof window !== "undefined") {
  (window as unknown as Record<string, unknown>).__bridgeConfig = {
    getDeepseekContinueDelayMs,
    setDeepseekContinueDelayMs,
  };
}
