import * as fs from "node:fs";
import { serveStaticUi } from "./lib/server/httpStatic";
import { logRawWs } from "./lib/server/logger";
import { broadcastUiState } from "./lib/server/orchestrator";
import { addLog, bridgeState } from "./lib/server/state";
import type { WsClientData } from "./lib/server/types";
import { handleExtensionMessage, handleUiMessage } from "./lib/server/wsHandlers";

const HOST = "127.0.0.1";
const PORT = Number.parseInt(process.env.GEMINI_BRIDGE_PORT ?? "5173", 10);
const LOCK_FILE = "/tmp/gemini_bridge_daemon.lock";

function acquireLock(): boolean {
  try {
    if (fs.existsSync(LOCK_FILE)) {
      const existingPid = Number.parseInt(fs.readFileSync(LOCK_FILE, "utf-8").trim(), 10);
      if (Number.isFinite(existingPid) && existingPid !== process.pid) {
        try {
          process.kill(existingPid, 0);
          return false;
        } catch {
          // Stale lockfile
        }
      }
    }
    fs.writeFileSync(LOCK_FILE, `${process.pid}\n`, "utf-8");
    return true;
  } catch {
    return true;
  }
}

function releaseLock(): void {
  try {
    if (fs.existsSync(LOCK_FILE)) {
      const pid = Number.parseInt(fs.readFileSync(LOCK_FILE, "utf-8").trim(), 10);
      if (pid === process.pid) fs.unlinkSync(LOCK_FILE);
    }
  } catch {
    // Ignore cleanup errors
  }
}

if (!acquireLock()) {
  console.error(`Another gemini-bridge instance is already running (lock: ${LOCK_FILE}).`);
  process.exit(1);
}

const server = Bun.serve<WsClientData>({
  hostname: HOST,
  port: PORT,
  fetch(req, bunServer) {
    const url = new URL(req.url);
    if (req.headers.get("upgrade")?.toLowerCase() === "websocket") {
      const kind: WsClientData["kind"] = url.pathname === "/ui" ? "ui" : "extension";
      const upgraded = bunServer.upgrade(req, { data: { kind } });
      if (upgraded) return undefined;
      return new Response("WebSocket upgrade failed", { status: 400 });
    }
    return serveStaticUi(req);
  },
  websocket: {
    open(ws) {
      if (ws.data.kind === "ui") {
        bridgeState.uiSockets.add(ws);
        addLog("Web UI dashboard connected", "info");
        broadcastUiState();
      } else {
        logRawWs("CONNECT", "server", "New extension WebSocket connection");
      }
    },
    message(ws, message) {
      const raw = typeof message === "string" ? message : new TextDecoder().decode(message);
      if (ws.data.kind === "ui") {
        handleUiMessage(ws, raw);
      } else {
        handleExtensionMessage(ws, raw);
      }
    },
    close(ws) {
      if (ws.data.kind === "ui") {
        bridgeState.uiSockets.delete(ws);
      } else if (ws.data.tabId) {
        const tabId = ws.data.tabId;
        bridgeState.tabs.delete(tabId);
        bridgeState.extSockets.delete(tabId);
        addLog(`Chrome tab closed: [${tabId}]`, "info");
        logRawWs("DISCONNECT", tabId, "Client disconnected");
        broadcastUiState();
      }
    },
  },
});

addLog(
  process.env.GEMINI_BRIDGE_DEV === "1"
    ? `Backend WS daemon listening on ws://${HOST}:${server.port} (proxied at http://localhost:5173)`
    : `Gemini Bridge running -> Web UI: http://localhost:${server.port} | Extension WS: ws://localhost:${server.port}/ws`,
  "info",
);

const shutdown = () => {
  void server.stop(true);
  releaseLock();
  process.exit(0);
};

process.on("SIGINT", shutdown);
process.on("SIGTERM", shutdown);
process.on("exit", releaseLock);
