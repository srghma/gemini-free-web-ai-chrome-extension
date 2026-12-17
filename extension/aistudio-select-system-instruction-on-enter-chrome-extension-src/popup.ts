import { CANONICAL_TOOL_DECLARATIONS } from "../src/shared/toolCallSchemas";

interface ExtensionSettings {
  systemInstructionIndex: number | null;
  defaultThinkingLevel: string;
  enableFunctionCalling: boolean;
}

const DEFAULTS: ExtensionSettings = {
  systemInstructionIndex: null,
  defaultThinkingLevel: "",
  enableFunctionCalling: false,
};

const sysIndexInput = document.getElementById("sys-index") as HTMLInputElement;
const thinkingSelect = document.getElementById("thinking-level") as HTMLSelectElement;
const fcCheckbox = document.getElementById("enable-function-calling") as HTMLInputElement;
const fcHint = document.getElementById("fc-hint");
const statusEl = document.getElementById("status");

if (fcHint) {
  const names = CANONICAL_TOOL_DECLARATIONS.map((d) => d.name).join(", ");
  fcHint.textContent = `Disables Grounding with Google Search, enables Function calling, and inserts ${CANONICAL_TOOL_DECLARATIONS.length} embedded declarations (${names}).`;
}

let statusTimer: ReturnType<typeof setTimeout> | null = null;
const showStatus = (msg: string): void => {
  if (!statusEl) return;
  statusEl.textContent = msg;
  if (statusTimer) clearTimeout(statusTimer);
  statusTimer = setTimeout(() => {
    if (statusEl) statusEl.textContent = "";
  }, 1500);
};

const render = (settings: ExtensionSettings): void => {
  sysIndexInput.value =
    typeof settings.systemInstructionIndex === "number" && settings.systemInstructionIndex >= 1
      ? String(settings.systemInstructionIndex)
      : "";
  thinkingSelect.value = settings.defaultThinkingLevel || "";
  fcCheckbox.checked = Boolean(settings.enableFunctionCalling);
};

void chrome.storage.local.get(DEFAULTS, render);

chrome.storage.onChanged.addListener((_changes, areaName) => {
  if (areaName !== "local") return;
  void chrome.storage.local.get(DEFAULTS, render);
});

sysIndexInput.addEventListener("input", () => {
  const raw = sysIndexInput.value.trim();
  if (raw === "") {
    void chrome.storage.local.set({ systemInstructionIndex: null }, () => showStatus("Saved"));
    return;
  }

  const parsed = Number(raw);
  if (Number.isInteger(parsed) && parsed >= 1) {
    void chrome.storage.local.set({ systemInstructionIndex: parsed }, () => showStatus("Saved"));
  } else {
    showStatus("Enter an integer >= 1 or leave empty");
  }
});

thinkingSelect.addEventListener("change", () => {
  void chrome.storage.local.set({ defaultThinkingLevel: thinkingSelect.value }, () =>
    showStatus("Saved")
  );
});

fcCheckbox.addEventListener("change", () => {
  void chrome.storage.local.set({ enableFunctionCalling: fcCheckbox.checked }, () =>
    showStatus("Saved")
  );
});
