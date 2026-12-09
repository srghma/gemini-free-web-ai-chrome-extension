import * as fs from "node:fs";
import * as os from "node:os";
import * as path from "node:path";
import { afterEach, describe, expect, it } from "bun:test";
import { loadSettings, saveSettings } from "../src/lib/server/settings";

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
  });

  it("persists and merges partial settings when GEMINI_BRIDGE_SETTINGS_PATH is set", () => {
    const root = makeTempDir("gb-settings-");
    const workDir = path.join(root, "workspace");
    fs.mkdirSync(workDir, { recursive: true });
    const settingsFile = path.join(root, "nested", "settings.json");
    process.env.GEMINI_BRIDGE_SETTINGS_PATH = settingsFile;

    saveSettings({ autoExecute: false, cwd: workDir });
    expect(fs.existsSync(settingsFile)).toBe(true);
    expect(loadSettings()).toEqual({ autoExecute: false, cwd: workDir });

    saveSettings({ autoExecute: true });
    expect(loadSettings()).toEqual({ autoExecute: true, cwd: workDir });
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
    expect(loadSettings()).toEqual({ autoExecute: false, cwd: fallbackCwd });

    fs.writeFileSync(settingsFile, "{invalid json", "utf-8");
    expect(loadSettings()).toEqual({ autoExecute: true, cwd: fallbackCwd });
  });
});
