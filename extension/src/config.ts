import systemInstruction from "./system-instruction.md?raw";

export const CONFIG = Object.freeze({
  wsUrl: "ws://127.0.0.1:8765",
  turnSettledMs: 1200,
});

export const TARGET_CONTENT = systemInstruction.trim();
