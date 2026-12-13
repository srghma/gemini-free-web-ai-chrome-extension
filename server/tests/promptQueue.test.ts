import * as fs from "node:fs";
import * as os from "node:os";
import * as path from "node:path";
import { afterEach, describe, expect, it } from "bun:test";
import {
  canDrainPromptQueue,
  cancelPromptQueueTimer,
  clearPromptQueue,
  decideQueueDrain,
  enqueuePrompt,
  latestTurnHasCommands,
  moveQueuedPrompt,
  removeQueuedPrompt,
  schedulePromptQueueDrain,
  sendQueuedPromptNow,
  updateQueuedPrompt,
} from "../src/lib/server/promptQueue";
import { saveSettings } from "../src/lib/server/settings";
import { bridgeState, getOrCreateTab } from "../src/lib/server/state";
import type { BridgeSocket } from "../src/lib/server/types";

describe("Prompt Queue", () => {
  const originalPath = process.env.GEMINI_BRIDGE_SETTINGS_PATH;
  const tempDirs: string[] = [];

  afterEach(() => {
    for (const tabId of bridgeState.tabs.keys()) {
      cancelPromptQueueTimer(tabId);
    }
    bridgeState.tabs.clear();
    bridgeState.extSockets.clear();
    bridgeState.currentTask = null;
    if (originalPath === undefined) {
      delete process.env.GEMINI_BRIDGE_SETTINGS_PATH;
    } else {
      process.env.GEMINI_BRIDGE_SETTINGS_PATH = originalPath;
    }
    for (const dir of tempDirs.splice(0)) {
      fs.rmSync(dir, { recursive: true, force: true });
    }
  });

  function setupSettings(patch: Parameters<typeof saveSettings>[0]): void {
    const dir = fs.mkdtempSync(path.join(os.tmpdir(), "gb-pq-"));
    tempDirs.push(dir);
    process.env.GEMINI_BRIDGE_SETTINGS_PATH = path.join(dir, "settings.json");
    saveSettings(patch);
  }

  it("supports enqueue, update, move, remove, and clear", () => {
    const tab = getOrCreateTab("tab-1");
    const first = enqueuePrompt(tab, " first ");
    const second = enqueuePrompt(tab, "second");
    expect(first?.text).toBe("first");
    expect(second?.text).toBe("second");
    expect(tab.promptQueue.map((q) => q.text)).toEqual(["first", "second"]);

    expect(moveQueuedPrompt(tab, second!.id, "up")).toBe(true);
    expect(tab.promptQueue.map((q) => q.text)).toEqual(["second", "first"]);

    expect(updateQueuedPrompt(tab, first!.id, "first edited")).toBe(true);
    expect(tab.promptQueue[1]?.text).toBe("first edited");

    expect(removeQueuedPrompt(tab, second!.id)).toBe(true);
    expect(tab.promptQueue.map((q) => q.text)).toEqual(["first edited"]);

    expect(clearPromptQueue(tab)).toBe(1);
    expect(tab.promptQueue).toEqual([]);
  });

  it("respects onlyIfNoCommands and pauseOnError gates", () => {
    setupSettings({ promptQueue: { autoSend: true, onlyIfNoCommands: true, pauseOnError: true } });
    const tab = getOrCreateTab("tab-gate");
    enqueuePrompt(tab, "next step");
    expect(canDrainPromptQueue(tab)).toBe(true);

    tab.turns = [
      {
        id: "t1",
        type: "ai_chat",
        status: "completed",
        chatContent: "EXECUTE\n```python\nprint(1)\n```",
        codeBlocks: [{ language: "python", code: "print(1)" }],
      },
    ];
    expect(canDrainPromptQueue(tab)).toBe(false);

    tab.turns = [
      {
        id: "t2",
        type: "ai_chat",
        status: "completed",
        chatContent: "All done.",
        codeBlocks: [],
      },
    ];
    expect(canDrainPromptQueue(tab)).toBe(true);

    tab.lastCommandFailed = true;
    expect(canDrainPromptQueue(tab)).toBe(false);
  });

  it("auto-drains with combineAll and supports sendQueuedPromptNow", async () => {
    setupSettings({ promptQueue: { autoSend: true, combineAll: true, delayMs: 20 } });
    const sentPayloads: string[] = [];
    bridgeState.extSockets.set("tab-send", {
      send: (raw: string) => {
        sentPayloads.push(raw);
      },
    } as unknown as BridgeSocket);

    const tab = getOrCreateTab("tab-send");
    enqueuePrompt(tab, "one");
    enqueuePrompt(tab, "two");
    schedulePromptQueueDrain(tab);

    await new Promise((r) => setTimeout(r, 60));
    expect(tab.promptQueue).toEqual([]);
    expect(sentPayloads.length).toBe(1);
    expect(JSON.parse(sentPayloads[0]!).text).toBe("one\n\ntwo");

    setupSettings({ promptQueue: { autoSend: false } });
    const manual = enqueuePrompt(tab, "manual");
    expect(sendQueuedPromptNow(tab, manual!.id)).toBe(true);
    expect(tab.promptQueue).toEqual([]);
    expect(sentPayloads.length).toBe(2);
    expect(JSON.parse(sentPayloads[1]!).text).toBe("manual");
  });

  it("decideQueueDrain evaluates skip, send_single, and send_combined purely", () => {
    const item1 = { id: "1", text: "first", createdAt: "2026-01-01T00:00:00" };
    const item2 = { id: "2", text: "second", createdAt: "2026-01-01T00:00:01" };
    const baseCfg = {
      autoSend: true,
      onlyIfNoCommands: true,
      combineAll: false,
      delayMs: 100,
      pauseOnError: true,
    };
    const baseSession = {
      promptQueue: [item1, item2],
      isPrinting: false,
      pendingVariantChoice: null,
      lastCommandFailed: false,
      turns: [],
      provider: "aistudio",
    };

    expect(decideQueueDrain(baseSession, baseCfg, false)).toEqual({
      t: "send_single",
      item: item1,
    });
    expect(decideQueueDrain(baseSession, { ...baseCfg, combineAll: true }, false)).toEqual({
      t: "send_combined",
      items: [item1, item2],
      combinedText: "first\n\nsecond",
    });
    expect(decideQueueDrain(baseSession, baseCfg, true)).toEqual({ t: "skip" });
    expect(decideQueueDrain({ ...baseSession, lastCommandFailed: true }, baseCfg, false)).toEqual({
      t: "skip",
    });
  });

  it("latestTurnHasCommands respects single python+ailib auto-exec vs stopped scripts", () => {
    expect(
      latestTurnHasCommands({
        provider: "aistudio",
        turns: [
          {
            id: "t1",
            type: "ai_chat",
            status: "completed",
            chatContent: "```python\nimport ailib\nprint(1)\n```",
            codeBlocks: [],
          },
        ],
      }),
    ).toBe(true);

    expect(
      latestTurnHasCommands({
        provider: "aistudio",
        turns: [
          {
            id: "t2",
            type: "ai_chat",
            status: "completed",
            chatContent: "```bash\necho hi\n```",
            codeBlocks: [],
          },
        ],
      }),
    ).toBe(false);
  });
});
