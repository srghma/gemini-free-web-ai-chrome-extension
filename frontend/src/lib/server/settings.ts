import * as fs from "node:fs";
import * as os from "node:os";
import * as path from "node:path";
import type { LogRotationConfig, PromptQueueConfig } from "../../../../shared/types";
import { getDefaultWorkDir } from "./env";

export interface PersistedSettings {
  autoExecute: boolean;
  cwd: string;
  promptQueue: PromptQueueConfig;
  logRotation: LogRotationConfig;
}

export interface PersistedSettingsPatch {
  autoExecute?: boolean;
  cwd?: string;
  promptQueue?: Partial<PromptQueueConfig>;
  logRotation?: Partial<LogRotationConfig>;
}

export const DEFAULT_PROMPT_QUEUE_CONFIG: PromptQueueConfig = {
  autoSend: true,
  onlyIfNoCommands: true,
  combineAll: false,
  delayMs: 500,
  pauseOnError: true,
};

export const DEFAULT_LOG_ROTATION_CONFIG: LogRotationConfig = {
  maxLines: 1_000_000,
  maxChars: 50_000_000,
  maxBackups: 3,
};

function normalizePromptQueue(
  raw: Partial<PromptQueueConfig> | undefined,
  fallback: PromptQueueConfig,
): PromptQueueConfig {
  const src = raw && typeof raw === "object" ? raw : {};
  return {
    autoSend: typeof src.autoSend === "boolean" ? src.autoSend : fallback.autoSend,
    onlyIfNoCommands:
      typeof src.onlyIfNoCommands === "boolean" ? src.onlyIfNoCommands : fallback.onlyIfNoCommands,
    combineAll: typeof src.combineAll === "boolean" ? src.combineAll : fallback.combineAll,
    delayMs:
      typeof src.delayMs === "number" && Number.isFinite(src.delayMs) && src.delayMs >= 0
        ? Math.floor(src.delayMs)
        : fallback.delayMs,
    pauseOnError: typeof src.pauseOnError === "boolean" ? src.pauseOnError : fallback.pauseOnError,
  };
}

function normalizeLogRotation(
  raw: Partial<LogRotationConfig> | undefined,
  fallback: LogRotationConfig,
): LogRotationConfig {
  const src = raw && typeof raw === "object" ? raw : {};
  return {
    maxLines:
      typeof src.maxLines === "number" && Number.isFinite(src.maxLines) && src.maxLines >= 1
        ? Math.floor(src.maxLines)
        : fallback.maxLines,
    maxChars:
      typeof src.maxChars === "number" && Number.isFinite(src.maxChars) && src.maxChars >= 1
        ? Math.floor(src.maxChars)
        : fallback.maxChars,
    maxBackups:
      typeof src.maxBackups === "number" && Number.isFinite(src.maxBackups) && src.maxBackups >= 0
        ? Math.floor(src.maxBackups)
        : fallback.maxBackups,
  };
}

export function getDefaultSettings(fallbackCwd = getDefaultWorkDir()): PersistedSettings {
  return {
    autoExecute: true,
    cwd: fallbackCwd,
    promptQueue: { ...DEFAULT_PROMPT_QUEUE_CONFIG },
    logRotation: { ...DEFAULT_LOG_ROTATION_CONFIG },
  };
}

export function decodeSettings(
  parsed: unknown,
  fallbackCwd: string,
  cwdExists: (dir: string) => boolean = fs.existsSync,
): PersistedSettings {
  const defaults = getDefaultSettings(fallbackCwd);
  const raw = (parsed && typeof parsed === "object" ? parsed : {}) as Partial<PersistedSettings>;
  const autoExecute = typeof raw.autoExecute === "boolean" ? raw.autoExecute : defaults.autoExecute;
  const cwd = typeof raw.cwd === "string" && raw.cwd && cwdExists(raw.cwd) ? raw.cwd : defaults.cwd;
  return {
    autoExecute,
    cwd,
    promptQueue: normalizePromptQueue(raw.promptQueue, defaults.promptQueue),
    logRotation: normalizeLogRotation(raw.logRotation, defaults.logRotation),
  };
}

export function applySettingsPatch(
  current: PersistedSettings,
  partial: PersistedSettingsPatch,
  cwdExists: (dir: string) => boolean = fs.existsSync,
): PersistedSettings {
  return {
    autoExecute:
      typeof partial.autoExecute === "boolean" ? partial.autoExecute : current.autoExecute,
    cwd:
      typeof partial.cwd === "string" && partial.cwd && cwdExists(partial.cwd)
        ? partial.cwd
        : current.cwd,
    promptQueue: normalizePromptQueue(partial.promptQueue, current.promptQueue),
    logRotation: normalizeLogRotation(partial.logRotation, current.logRotation),
  };
}

function getSettingsPath(): string {
  if (process.env.GEMINI_BRIDGE_SETTINGS_PATH) {
    return process.env.GEMINI_BRIDGE_SETTINGS_PATH;
  }
  const configHome = process.env.XDG_CONFIG_HOME || path.join(os.homedir(), ".config");
  return path.join(configHome, "gemini-bridge", "settings.json");
}

function isTestProcess(): boolean {
  return (
    !process.env.GEMINI_BRIDGE_SETTINGS_PATH &&
    (process.env.NODE_ENV === "test" || Bun.main.endsWith(".test.ts"))
  );
}

export function loadSettings(): PersistedSettings {
  const fallbackCwd = getDefaultWorkDir();
  const defaults = getDefaultSettings(fallbackCwd);

  if (isTestProcess()) return defaults;

  const filePath = getSettingsPath();
  try {
    if (!fs.existsSync(filePath)) return defaults;
    const parsed: unknown = JSON.parse(fs.readFileSync(filePath, "utf-8"));
    return decodeSettings(parsed, fallbackCwd, fs.existsSync);
  } catch {
    return defaults;
  }
}

export function saveSettings(partial: PersistedSettingsPatch): void {
  if (isTestProcess()) return;

  const next = applySettingsPatch(loadSettings(), partial, fs.existsSync);
  const filePath = getSettingsPath();
  try {
    fs.mkdirSync(path.dirname(filePath), { recursive: true });
    fs.writeFileSync(filePath, JSON.stringify(next, null, 2), "utf-8");
  } catch {
    // Non-fatal if config dir is read-only
  }
}
