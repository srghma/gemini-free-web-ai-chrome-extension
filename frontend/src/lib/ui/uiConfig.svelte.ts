export interface UiConfig {
  foldCodeBlocks: boolean;
  maxCodeLines: number;
  foldUserMessages: boolean;
  compactMode: boolean;
  allowEmptyLangExecute: boolean;
}

const STORAGE_KEY = "gemini_bridge_ui_config_v1";

const DEFAULT_CONFIG: UiConfig = {
  foldCodeBlocks: true,
  maxCodeLines: 20,
  foldUserMessages: true,
  compactMode: true,
  allowEmptyLangExecute: true,
};

function loadInitial(): UiConfig {
  if (typeof localStorage === "undefined") return { ...DEFAULT_CONFIG };
  try {
    const raw = localStorage.getItem(STORAGE_KEY);
    if (!raw) return { ...DEFAULT_CONFIG };
    const parsed = JSON.parse(raw) as Partial<UiConfig>;
    return {
      ...DEFAULT_CONFIG,
      ...parsed,
      maxCodeLines:
        typeof parsed.maxCodeLines === "number" && parsed.maxCodeLines >= 3
          ? Math.floor(parsed.maxCodeLines)
          : DEFAULT_CONFIG.maxCodeLines,
    };
  } catch {
    return { ...DEFAULT_CONFIG };
  }
}

class UiConfigStore {
  value = $state<UiConfig>(loadInitial());

  update(partial: Partial<UiConfig>): void {
    this.value = { ...this.value, ...partial };
    if (typeof localStorage !== "undefined") {
      try {
        localStorage.setItem(STORAGE_KEY, JSON.stringify(this.value));
      } catch {}
    }
  }

  reset(): void {
    this.update(DEFAULT_CONFIG);
  }
}

export const uiConfig = new UiConfigStore();
