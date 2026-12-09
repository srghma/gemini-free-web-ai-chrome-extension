import * as fs from "node:fs";
import * as os from "node:os";
import * as path from "node:path";
import { getDefaultWorkDir } from "./env";

export interface PersistedSettings {
  autoExecute: boolean;
  cwd: string;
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
  const defaults: PersistedSettings = {
    autoExecute: true,
    cwd: getDefaultWorkDir(),
  };

  if (isTestProcess()) return defaults;

  const filePath = getSettingsPath();
  try {
    if (!fs.existsSync(filePath)) return defaults;
    const raw = JSON.parse(fs.readFileSync(filePath, "utf-8")) as Partial<PersistedSettings>;
    const autoExecute =
      typeof raw.autoExecute === "boolean" ? raw.autoExecute : defaults.autoExecute;
    const cwd =
      typeof raw.cwd === "string" && raw.cwd && fs.existsSync(raw.cwd) ? raw.cwd : defaults.cwd;
    return { autoExecute, cwd };
  } catch {
    return defaults;
  }
}

export function saveSettings(partial: Partial<PersistedSettings>): void {
  if (isTestProcess()) return;

  const current = loadSettings();
  const next: PersistedSettings = {
    autoExecute: partial.autoExecute ?? current.autoExecute,
    cwd: partial.cwd ?? current.cwd,
  };

  const filePath = getSettingsPath();
  try {
    fs.mkdirSync(path.dirname(filePath), { recursive: true });
    fs.writeFileSync(filePath, JSON.stringify(next, null, 2), "utf-8");
  } catch {
    // Non-fatal if config dir is read-only
  }
}
