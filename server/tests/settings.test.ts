import * as fs from "node:fs";
import * as os from "node:os";
import * as path from "node:path";
import { afterEach, describe, expect, it } from "bun:test";
import {
  DEFAULT_LOG_ROTATION_CONFIG,
  DEFAULT_PROMPT_QUEUE_CONFIG,
  applySettingsPatch,
  decodeSettings,
  loadSettings,
  saveSettings,
} from "../src/lib/server/settings";

describe("Server Settings Persistence", () => {
  const originalPath = process.env.GEMINI_BRIDGE_SETTINGS_PATH;
  const tempDirs: string[] = [];

  afterEach(() => {
    if (originalPath === undefined) {
      delete process.env.GEMINI_BRIDGE_SETTINGS_PATH;
    } else {
      process.env.GEMINI_BRIDGE_SETTINGS_PATH = originalPath;
    }
    for (const dir of tempDirs.splice(0)) {
      fs.rmSync(dir, { recursive: true, force: true });
    }
  });

  function makeTempDir(prefix: string): string {
    const dir = fs.mkdtempSync(path.join(os.tmpdir(), prefix));
    tempDirs.push(dir);
    return dir;
  }

  it("skips disk reads and writes during test runs when GEMINI_BRIDGE_SETTINGS_PATH is unset", () => {
    delete process.env.GEMINI_BRIDGE_SETTINGS_PATH;
    saveSettings({ autoExecute: false, cwd: os.tmpdir() });
    const loaded = loadSettings();
    expect(loaded.autoExecute).toBe(true);
    expect(loaded.promptQueue).toEqual(DEFAULT_PROMPT_QUEUE_CONFIG);
    expect(loaded.logRotation).toEqual(DEFAULT_LOG_ROTATION_CONFIG);
  });

  it("persists and merges partial settings when GEMINI_BRIDGE_SETTINGS_PATH is set", () => {
    const root = makeTempDir("gb-settings-");
    const workDir = path.join(root, "workspace");
    fs.mkdirSync(workDir, { recursive: true });
    const settingsFile = path.join(root, "nested", "settings.json");
    process.env.GEMINI_BRIDGE_SETTINGS_PATH = settingsFile;

    saveSettings({ autoExecute: false, cwd: workDir });
    expect(fs.existsSync(settingsFile)).toBe(true);
    expect(loadSettings()).toEqual({
      autoExecute: false,
      cwd: workDir,
      promptQueue: DEFAULT_PROMPT_QUEUE_CONFIG,
      logRotation: DEFAULT_LOG_ROTATION_CONFIG,
    });

    saveSettings({ autoExecute: true });
    expect(loadSettings()).toEqual({
      autoExecute: true,
      cwd: workDir,
      promptQueue: DEFAULT_PROMPT_QUEUE_CONFIG,
      logRotation: DEFAULT_LOG_ROTATION_CONFIG,
    });
  });

  it("persists and validates promptQueue and logRotation settings", () => {
    const root = makeTempDir("gb-settings-queue-");
    const settingsFile = path.join(root, "settings.json");
    process.env.GEMINI_BRIDGE_SETTINGS_PATH = settingsFile;
    const fallbackCwd = loadSettings().cwd;

    saveSettings({
      promptQueue: { autoSend: false, onlyIfNoCommands: false, delayMs: 1200 },
      logRotation: { maxLines: 5000, maxBackups: 0 },
    });

    expect(loadSettings()).toEqual({
      autoExecute: true,
      cwd: fallbackCwd,
      promptQueue: {
        autoSend: false,
        onlyIfNoCommands: false,
        combineAll: false,
        delayMs: 1200,
        pauseOnError: true,
      },
      logRotation: {
        maxLines: 5000,
        maxChars: DEFAULT_LOG_ROTATION_CONFIG.maxChars,
        maxBackups: 0,
      },
    });

    fs.writeFileSync(
      settingsFile,
      JSON.stringify({
        promptQueue: { autoSend: "nope", delayMs: -10, combineAll: true },
        logRotation: { maxLines: 0, maxChars: -5, maxBackups: -1 },
      }),
      "utf-8",
    );

    expect(loadSettings()).toEqual({
      autoExecute: true,
      cwd: fallbackCwd,
      promptQueue: {
        ...DEFAULT_PROMPT_QUEUE_CONFIG,
        combineAll: true,
      },
      logRotation: DEFAULT_LOG_ROTATION_CONFIG,
    });
  });

  it("falls back to default cwd for missing directories and corrupt JSON", () => {
    const root = makeTempDir("gb-settings-bad-");
    const settingsFile = path.join(root, "settings.json");
    process.env.GEMINI_BRIDGE_SETTINGS_PATH = settingsFile;

    const fallbackCwd = loadSettings().cwd;

    fs.writeFileSync(
      settingsFile,
      JSON.stringify({ autoExecute: false, cwd: path.join(root, "does-not-exist") }),
      "utf-8",
    );
    expect(loadSettings()).toEqual({
      autoExecute: false,
      cwd: fallbackCwd,
      promptQueue: DEFAULT_PROMPT_QUEUE_CONFIG,
      logRotation: DEFAULT_LOG_ROTATION_CONFIG,
    });

    fs.writeFileSync(settingsFile, "{invalid json", "utf-8");
    expect(loadSettings()).toEqual({
      autoExecute: true,
      cwd: fallbackCwd,
      promptQueue: DEFAULT_PROMPT_QUEUE_CONFIG,
      logRotation: DEFAULT_LOG_ROTATION_CONFIG,
    });
  });

  it("decodeSettings and applySettingsPatch work purely without disk I/O", () => {
    const exists = (dir: string) => dir === "/valid";
    const decoded = decodeSettings(
      { autoExecute: false, cwd: "/missing", promptQueue: { delayMs: 250 } },
      "/fallback",
      exists,
    );
    expect(decoded.autoExecute).toBe(false);
    expect(decoded.cwd).toBe("/fallback");
    expect(decoded.promptQueue.delayMs).toBe(250);
    expect(decoded.logRotation).toEqual(DEFAULT_LOG_ROTATION_CONFIG);

    const patched = applySettingsPatch(
      decoded,
      { cwd: "/valid", logRotation: { maxBackups: 5 } },
      exists,
    );
    expect(patched.cwd).toBe("/valid");
    expect(patched.promptQueue.delayMs).toBe(250);
    expect(patched.logRotation.maxBackups).toBe(5);
  });
});
