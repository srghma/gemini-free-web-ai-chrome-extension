const DEFAULTS = {
  systemInstructionIndex: null,
  defaultThinkingLevel: "",
};

const sysIndexInput = document.getElementById("sys-index");
const thinkingSelect = document.getElementById("thinking-level");
const statusEl = document.getElementById("status");

let statusTimer = null;
const showStatus = (msg) => {
  statusEl.textContent = msg;
  clearTimeout(statusTimer);
  statusTimer = setTimeout(() => {
    statusEl.textContent = "";
  }, 1500);
};

const render = (settings) => {
  sysIndexInput.value =
    typeof settings.systemInstructionIndex === "number" && settings.systemInstructionIndex >= 1
      ? String(settings.systemInstructionIndex)
      : "";
  thinkingSelect.value = settings.defaultThinkingLevel || "";
};

chrome.storage.local.get(DEFAULTS, render);

chrome.storage.onChanged.addListener((changes, areaName) => {
  if (areaName !== "local") return;
  chrome.storage.local.get(DEFAULTS, render);
});

sysIndexInput.addEventListener("input", () => {
  const raw = sysIndexInput.value.trim();
  if (raw === "") {
    chrome.storage.local.set({ systemInstructionIndex: null }, () => showStatus("Saved"));
    return;
  }

  const parsed = Number(raw);
  if (Number.isInteger(parsed) && parsed >= 1) {
    chrome.storage.local.set({ systemInstructionIndex: parsed }, () => showStatus("Saved"));
  } else {
    showStatus("Enter an integer >= 1 or leave empty");
  }
});

thinkingSelect.addEventListener("change", () => {
  chrome.storage.local.set({ defaultThinkingLevel: thinkingSelect.value }, () =>
    showStatus("Saved")
  );
});
