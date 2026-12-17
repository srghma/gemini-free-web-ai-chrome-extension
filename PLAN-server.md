# Updated Implementation Plan: Lean `backend/Server` (`lean-tea`) + Shared `Common` Execution + Pure `TsJsonCodecExtra` + Static SvelteKit UI (Phase 1 & Phase 2)

## Current Status Snapshot (Verified in Workspace)

- **Done**:
  - `backend/Common/{Exec,CommandExec,Formatter}.lean`, `backend/Common.lean`, and `backend/RawExecute/Main.lean` are unified and `lake build Common RawExecute.Main raw-execute` + `raw-execute --dry-run` pass.
  - `backend/TsJsonCodecExtra/{Schema,Codec,Constructors}.lean` and `backend/TsJsonCodecExtra.lean` are written, added to `backend/lakefile.toml`, and `lake build TsJsonCodecExtra` passes.
  - `backend/ApiTypes/{Common,Extension,Frontend}/**/*.lean`, `backend/ApiTypes.lean`, and `backend/GenerateTs/Main.lean` are written and added to `backend/lakefile.toml` (248/249 build jobs pass).
- **Remaining / Fixes Needed**:
  1. Fix `tsTaggedEventCodec` macro syntax in `backend/TsJsonCodecExtra/Constructors.lean` (resolving the `elabDoElems1` error in `backend/ApiTypes/Extension/Envelope/In.lean:26`) and run `lake exe generate-ts ../shared`.
  2. Fix `backend/check-modules.py` (skip dot-prefixed dirs like `.GenerateGoogleAiFunctions` / `.lake`, remove `"GenerateGoogleAiFunctions"`, add `"TsJsonCodecExtra"`, `"ApiTypes"`, `"GenerateTs"`, `"Server"`, and run `--write` to sync barrels).
  3. Implement `backend/Server/` migration to `lean-tea` + single global sequential `Server.Queue` + Phase 1 & Phase 2 endpoints, and update `backend/ServerSpec/`.
  4. Relocate legacy `shared/` helpers to `frontend/src/lib/shared/` & `extension/src/shared/`, delete the Bun/TS server, update `frontend/` (long-polling REST client, active-task bar split from `LogsDrawer`, Stop/Cancel buttons, `stopOnError` + `maxRpm` in `SettingsModal`), update `extension/`, and update `justfile`.

---

## Architecture Overview

- **Chrome Extension ↔ Lean Server**: RFC 6455 WebSocket on `ws://127.0.0.1:5173/ws` multiplexing multiple AI tabs (`aistudio`, `chatgpt`, `deepseek`, `qwen`).
- **Static SvelteKit Web UI ↔ Lean Server**: Plain HTTP REST API (`POST /api/*`) + long-polling `GET /api/state?since=<ver>` (25s timeout, waking immediately via `IO.Promise Unit` waiters) for live updates (streaming turns, running task output, execution results, logs, prompt queue).
- **Static Asset Serving**: `backend/Server` serves `frontend/build/` (built by `@sveltejs/adapter-static` configured in `frontend/vite.config.ts`) via `LeanTea.Net.SafePath.under` with SPA fallback to `index.html`.
- **Shared AI Command Execution (`Common` + `RawExecute` + `Server`)**:
  - Single canonical `Common.extractExecutableItems`, `Common.runToolCommand` / `Common.runCommand`, and `Common.Formatter` operating directly on `AiResponseParser.ToolCommand` / `Command` / `ExecutableByServerCodeLang` / `ValidFilePath` / `ValidMinutesDuration`.
- **Single Global Sequential Queue (`Server.Queue`)**:
  - Remove `Mutability`, `TaskKind`, `runningReadonly`, `takeReadonly`, and parallel task launching.
  - Execute all tasks in a single global FIFO sequence (`running : Option Nat := none`), guaranteeing deterministic ordering and eliminating concurrent `cwd`/file races.
- **Pure Compositional Codec-Driven TypeScript Codegen (`TsJsonCodecExtra` + `ApiTypes` + `generate-ts`)**:
  - Pure `TsJsonCodec` / `TsJPropCodec` (using `~:` for `TsJPropCodec.lcmap` to avoid clashing with `Codec.lean`'s global `~`) / `TsNamedCodec` values—zero `@[ts_export]` attributes or `PersistentEnvExtension`.
  - `GenerateTs/Main.lean` renders `ApiTypes.allTsDecls` into `shared/{common,extension,frontend}/**/*.ts`.
- **Relocate Legacy `shared/` Helpers**: Move hand-written TS utilities out of `shared/` into `frontend/src/lib/shared/` and `extension/src/shared/`, leaving `shared/` exclusively for git-tracked, `generate-ts`-generated wire types.
- **Build & Serve Workflow (`justfile`)**: Remove `dev`, `srv-dev`, `srv-start`, `srv-test`. `just build` runs `backend-generate-ts`, `ext-build`, `srv-build`, and `backend-lake-build-all`; `just serve` runs `just build` then `just backend-exe-server`.

```mermaid
flowchart TB
    CodecLib["backend/TsJsonCodecExtra.lean<br/>(Pure JsonCodec + TsType AST + TsNamedCodec)"]
    LeanTypes["backend/ApiTypes/{Common,Extension,Frontend}/**/*.lean<br/>(pure TsJsonCodec + TsDecl values)"]
    GenTs["lake exe generate-ts ../shared<br/>(renders ApiTypes.allTsDecls)"]
    TsTypes["shared/{common,extension,frontend}/**/*.ts<br/>(tracked in git)"]
    Ext["Chrome Extension (extension/)<br/>imports shared/extension + shared/common"]
    UI["Static SvelteKit SPA (frontend/build/)<br/>imports shared/frontend + shared/common"]
    Common["backend/Common/{Exec,CommandExec,Formatter}.lean<br/>(uses AiResponseParser.ToolCommand directly)"]
    Raw["backend/RawExecute/Main.lean"]
    Srv["backend/Server (Lean 4 + lean-tea, global sequential Queue)<br/>:5173"]

    CodecLib --> LeanTypes --> GenTs --> TsTypes
    TsTypes --> Ext
    TsTypes --> UI
    Common --> Raw
    Common --> Srv
    Ext <-->|"WebSocket /ws"| Srv
    UI -->|"Static GET /* (SafePath)"| Srv
    UI <-->|"REST POST /api/* & Long-Poll GET /api/state?since=ver"| Srv
```

---

## Remaining Work Breakdown

### 1. Finish `TsJsonCodecExtra` Codegen & `backend/check-modules.py`

#### [MODIFY] [TsJsonCodecExtra/Constructors.lean](file:///home/srghma/projects/gemini-free-web-ai/backend/TsJsonCodecExtra/Constructors.lean) & [ApiTypes/Extension/Envelope/In.lean](file:///home/srghma/projects/gemini-free-web-ai/backend/ApiTypes/Extension/Envelope/In.lean)
- Fix `tsTaggedEventCodec` macro expansion (or implement `ExtensionWsIn` directly via `TsJsonCodecExtra.taggedUnion` / clean `match` expansion without `elabDoElems1` error).
- Build `ApiTypes` + `generate-ts` and run `cd backend && lake exe generate-ts ../shared` to generate `shared/{common,extension,frontend}/**/*.ts` and inspect the emitted TypeScript output.

#### [MODIFY] [check-modules.py](file:///home/srghma/projects/gemini-free-web-ai/backend/check-modules.py)
- Update `DIRS` to remove `"GenerateGoogleAiFunctions"` and add `"TsJsonCodecExtra"`, `"ApiTypes"`, `"GenerateTs"`, `"Server"`.
- Ignore dot-prefixed directories (`.lake`, `.GenerateGoogleAiFunctions`) when scanning for dead `.lean` files.
- Run `python3 backend/check-modules.py --write` to update top-level barrel files (`AiResponseParser.lean`, `Common.lean`, `ServerSpec.lean`, etc.) and verify `0 dead files`.

---

### 2. Lean Server (`backend/Server/`) Migration to `lean-tea` + Sequential Global Queue

Replace `Std.Http` with `LeanTea.Net.Server.serveConcurrent` (and `serveLoopConcurrent` on bound `Socket.Server` for ephemeral-port tests), `LeanTea.Net.WebSocketServer`, `LeanTea.Net.Http`, and `LeanTea.Net.SafePath`.

#### Phase 1 Server Modules
- **[MODIFY] [Config.lean](file:///home/srghma/projects/gemini-free-web-ai/backend/Server/Config.lean)**:
  - Add `--static-dir <path>` (default `../frontend/build`), `--exports-dir <path>` (default `../exports`), `--settings-path <path>` (override for `$XDG_CONFIG_HOME/gemini-bridge/settings.json`).
  - Set default `--max-rpm` to `15`.
- **[MODIFY] [Task.lean](file:///home/srghma/projects/gemini-free-web-ai/backend/Server/Task.lean)**:
  - **Delete `Mutability` and `TaskKind`**.
  - Store `cmd : AiResponseParser.ToolCommand` directly (plus `id`, `tabId`, `batchId`, `blockId?`, `action : CodeBlockAction`, `autoSubmit`, `displayPath`, `langLabel`, `timeoutSec`).
- **[MODIFY] [Queue.lean](file:///home/srghma/projects/gemini-free-web-ai/backend/Server/Queue.lean)**:
  - **Single global sequential FIFO queue**:
    - `pending : Array Task := #[]`
    - `running : Option Nat := none`
    - `completed : Array TaskResult := #[]`
    - `schedule`: if `running.isNone` and `pending[0]? = some head`, pop `head` and set `running := some head.id`; otherwise return `none`.
    - `complete`: clears `running` when `running == some r.taskId` and pushes `r` onto `completed`.
    - Keep `cancelBatchPending` (`stopOnError`) and `isIdle := pending.isEmpty && running.isNone`.
- **[MODIFY] [Runner.lean](file:///home/srghma/projects/gemini-free-web-ai/backend/Server/Runner.lean) & [Worker.lean](file:///home/srghma/projects/gemini-free-web-ai/backend/Server/Worker.lean)**:
  - `Runner.runTask` delegates directly to `Common.runToolCommand task.cmd cwd (some cancelToken) false onOut onErr`.
  - `Worker.workerLoop` launches at most one task at a time from the sequential queue (`schedule`), updates `tab.cwd` (and persists via `Settings`) if `.core (.cd _)` succeeds, streams `onOut`/`onErr` lines into `currentTask.tail` + `bumpVersion`, records `codeResults[blockId]` + formatted AI reply (`Common.Formatter`), handles `stopOnError` via `rt.stopOnError`, and auto-submits batch replies when a batch finishes (unless cancelled!).
- **[MODIFY] [State.lean](file:///home/srghma/projects/gemini-free-web-ai/backend/Server/State.lean)**:
  - `version : Nat` + `waiters : List (IO.Promise Unit)` with `bumpVersion` and `waitForUpdate (since : Nat) (timeoutMs : Nat := 25000)` for `GET /api/state?since=<ver>`.
  - `tabs`, `extSockets` (`LeanTea.Net.WebSocketServer.Conn`), `logs` (capped ring/array of `LogEntryDto`), `codeResults`, `runningBlockIds`, `currentTask`, `batchTrackers`, `cancelledTaskIds`, mutable `stopOnError : IO.Ref Bool` / `maxRpm : IO.Ref Nat`, `rateLimiter`, and `promptQueueTimers`.
- **[NEW] [TabDispatch.lean](file:///home/srghma/projects/gemini-free-web-ai/backend/Server/TabDispatch.lean)**:
  - Uses `Common.extractExecutableItems (AiResponseParser.parseResponse ...)` to enqueue `.command` items onto the single global sequential queue.
  - Implements `mergeTabTurns` (respecting `editedTurnIds`), `checkAndDispatchSettledTurns` (marking existing history handled on `tab_connected` and sending `StatusRunningOut` on dispatch), `dispatchCodeBlockExecution`, `dispatchCodeBlockWrite`, `dispatchTurnManualCommands`, and `applyUserVariantChoice`.
- **[NEW] [WsRouter.lean](file:///home/srghma/projects/gemini-free-web-ai/backend/Server/WsRouter.lean)**:
  - `WebSocketServer.Router` upgrading `/ws`, decoding `ApiTypes.Extension.Envelope.In`, logging raw WS frames (Phase 2 `Logger`), handling `tab_connected`, `tab_chat_update` (preserving `Option (Option PreferenceVoteData)` tri-state), `export_chat_json`, `tab_disconnected`, cleaning up on close/EOF, and sending `ApiTypes.Extension.{StatusRunning,SubmitPrompt,SelectVariant,TriggerExport}.Out` frames.
- **[MODIFY] [Http.lean](file:///home/srghma/projects/gemini-free-web-ai/backend/Server/Http.lean)**:
  - `GET /health`
  - Long-poll `GET /api/state?since=<ver>` (returns `GetStateOut` encoded via `getStateOutNamed.codec`)
  - Phase 1 `POST /api/*` routes decoded/encoded via `ApiTypes.Frontend.*`:
    - `POST /api/tabs/set-cwd`
    - `POST /api/tabs/set-auto-execute`
    - `POST /api/tabs/execute-block`
    - `POST /api/tabs/write-block`
    - `POST /api/tabs/run-turn-commands`
    - `POST /api/tabs/edit-turn`
    - `POST /api/tabs/select-variant`
    - `POST /api/tabs/submit-prompt`
    - `POST /api/tabs/export`
    - `POST /api/tasks/cancel` (**Stop/Cancel**: cancels `CancelToken`, marks task cancelled so batch suppresses AI reply submission, preserves captured partial `stdout`/`stderr` in `codeResults[blockId]` with `cancelled := true`, clears `runningBlocks`, continues global queue)
  - Static file serving from `cfg.staticDir` using `LeanTea.Net.SafePath.under` with MIME content types and SPA fallback to `index.html`.
- **[MODIFY] [Main.lean](file:///home/srghma/projects/gemini-free-web-ai/backend/Server/Main.lean) & [Server.lean](file:///home/srghma/projects/gemini-free-web-ai/backend/Server.lean)**:
  - Use `LeanTea.Net.Server.serveConcurrent`, PID lock, and `workerLoop`.

#### Phase 2 Server Modules
- **[NEW] [Settings.lean](file:///home/srghma/projects/gemini-free-web-ai/backend/Server/Settings.lean)**: Load/patch/persist `$XDG_CONFIG_HOME/gemini-bridge/settings.json` (or `--settings-path` / `GEMINI_BRIDGE_SETTINGS_PATH`): `autoExecute`, `cwd`, `stopOnError`, `maxRpm` (default `15`), `promptQueue`, `logRotation`.
- **[NEW] [Logger.lean](file:///home/srghma/projects/gemini-free-web-ai/backend/Server/Logger.lean)**: `bridge_execution.log` and `bridge_websocket_raw.log` under `cfg.stateDir` with line/char rotation (`maxLines`, `maxChars`, `maxBackups`) and `/tmp/gemini_bridge_logs/cmd_*.log` saving + truncation.
- **[NEW] [FsOps.lean](file:///home/srghma/projects/gemini-free-web-ai/backend/Server/FsOps.lean)**: `listDirectories` (`POST /api/fs/list-dirs`), `planWriteFiles` (`POST /api/fs/plan-extract`), `applyWriteFiles` (`POST /api/fs/apply-extract`).
- **[NEW] [RateLimiter.lean](file:///home/srghma/projects/gemini-free-web-ai/backend/Server/RateLimiter.lean)**: Per-tab sliding-window 60s rate limiter enforcing `maxRpm` (default `15`) on outgoing `submit_prompt` calls (auto-replies & prompt-queue drains; `0` = unlimited).
- **[NEW] [PromptQueue.lean](file:///home/srghma/projects/gemini-free-web-ai/backend/Server/PromptQueue.lean)**: `enqueue`, `remove`, `update`, `clear`, `move`, `sendNow`, `decideQueueDrain` (`autoSend`, `onlyIfNoCommands`, `combineAll`, `delayMs`, `pauseOnError`), delayed drain task per `tabId`, gated through `RateLimiter`.
- **[MODIFY] [Http.lean](file:///home/srghma/projects/gemini-free-web-ai/backend/Server/Http.lean)**: Wire Phase 2 routes (`/api/fs/list-dirs`, `/api/fs/plan-extract`, `/api/fs/apply-extract`, `/api/prompt-queue/*`, `/api/config`).

---

### 3. Update `ServerSpec` for Sequential Queue, Codegen, Phase 1/2, & `lean-tea` HTTP/WS

- **[MODIFY] [ServerSpec/Spec.lean](file:///home/srghma/projects/gemini-free-web-ai/backend/ServerSpec/Spec.lean)** & **[ServerSpec/Runner/Spec.lean](file:///home/srghma/projects/gemini-free-web-ai/backend/ServerSpec/Runner/Spec.lean)**:
  - Fix `ServerSpec.RunnerSpec` import to `ServerSpec.Runner.Spec` (and remove unused `ServerSpec/Runner/Utils.lean` or import it).
  - Rewrite `queueSpec` for the single global sequential FIFO queue (`schedule` launches at most 1 when `running.isNone`, `complete` clears `running`, `cancelBatchPending` handles `stopOnError`).
  - Add specs for:
    - `TsJsonCodecExtra` + `ApiTypes` round-trip & generated TS validation (`Common`, `Extension`, `Frontend`).
    - `Common.CommandExec` extraction & execution (`dryRun`, `cd`, `write`, `delete`).
    - `Server.Settings`, `Server.FsOps`, `Server.RateLimiter` (`maxRpm = 15`), `Server.PromptQueue`, and `Server.Logger`.
    - Live `lean-tea` HTTP + WebSocket integration test (`serveLoopConcurrent` on ephemeral port): `/ws` `tab_connected` + `tab_chat_update`, `GET /api/state?since=...` long-poll wakeup, `POST /api/tabs/execute-block`, `POST /api/tasks/cancel` (verifying stdout preservation & suppressed AI reply), Phase 2 endpoints, and static serving + SPA `index.html` fallback.

---

### 4. Relocate Legacy `shared/`, Delete Bun/TS Server, Update Frontend & Extension

#### [MOVE] Relocate hand-written `shared/` helpers
- Move `frontend`-used helpers (`commandParser.ts`, `langDetect.ts`, `mdExtractor.ts`, `responseBlocks.ts`, `toolCallMapper.ts`, `toolCalls.ts`, `toolCalls/*`, `types.ts`, `xmlProtocol.ts`) into `frontend/src/lib/shared/`, updating them to import generated wire DTOs (`ExtractedTurn`, `CodeBlockResultDto`, `PlannedWriteItem`, etc.) from `../../../../shared/{common,frontend}/...`.
- Move `extension`-used helpers (`toolCallSchemas.ts`, `toolCalls/jsonScan.ts`) into `extension/src/shared/`.
- Update imports across `frontend/src/`, `frontend/tsconfig.json`, `extension/src/`, `extension/aistudio-select-system-instruction-on-enter-chrome-extension-src/`, and `extension/tsconfig.json`.
- Update `extension/src/ws/client.ts` and `extension/src/content.ts` to type WS messages using generated `shared/extension/...` and `shared/common/...`.

#### [DELETE] Remove Legacy Bun/TS Server & Hand-written `shared/`
- Delete `frontend/src/cli.ts`, `frontend/src/lib/server/` (17 files), `frontend/tests/` (6 tests), and empty `frontend/server/`.
- Remove legacy hand-written files from `shared/`, leaving only git-tracked generated `shared/{common,extension,frontend}/`.

#### [MODIFY] [frontend/vite.config.ts](file:///home/srghma/projects/gemini-free-web-ai/frontend/vite.config.ts) & [frontend/tsconfig.json](file:///home/srghma/projects/gemini-free-web-ai/frontend/tsconfig.json)
- Remove `geminiBridgeDevPlugin()` and `/ui` + `/ws` proxy rules from `frontend/vite.config.ts`; keep `tailwindcss()`, `sveltekit({ adapter: adapter({ fallback: "index.html" }) })`, and `@core` alias.
- Remove `"tests"` from `frontend/tsconfig.json` `include`.

#### [MODIFY] [frontend/src/lib/ui/bridge.svelte.ts](file:///home/srghma/projects/gemini-free-web-ai/frontend/src/lib/ui/bridge.svelte.ts)
- Replace `WebSocket` (`/ui`) with a `fetch` + `AbortController` long-polling loop on `GET /api/state?since=${this.stateVersion}`.
- Wire all Phase 1 & Phase 2 actions to REST endpoints typed with `shared/frontend/*/in` and `shared/frontend/*/out`, including `cancelTask(taskId?, blockId?)` (`POST /api/tasks/cancel`) and `setServerConfig` (`stopOnError`, `maxRpm`, `promptQueue`, `logRotation` via `POST /api/config`).

#### [MODIFY] UI Components ([LogsDrawer.svelte](file:///home/srghma/projects/gemini-free-web-ai/frontend/src/lib/components/LogsDrawer.svelte), [CodeBlockCard.svelte](file:///home/srghma/projects/gemini-free-web-ai/frontend/src/lib/components/CodeBlockCard.svelte), [TurnCard.svelte](file:///home/srghma/projects/gemini-free-web-ai/frontend/src/lib/components/TurnCard.svelte), [SettingsModal.svelte](file:///home/srghma/projects/gemini-free-web-ai/frontend/src/lib/components/SettingsModal.svelte), [+page.svelte](file:///home/srghma/projects/gemini-free-web-ai/frontend/src/routes/+page.svelte))
- **Split active running command from Execution Queue & Logs**: Move `"Running <LANG> (idx/total)"` + live tail + **Stop** button out of `LogsDrawer.svelte` into a dedicated active-task bar in `+page.svelte`.
- **Stop/Cancel button**: Add Stop button on running `CodeBlockCard`s and the active-task bar calling `bridge.cancelTask(...)`.
- **SettingsModal**: Add controls for `stopOnError` (stop mutating batch on failure) and `maxRpm` (per-tab max AI requests/min, default `15`) backed by `POST /api/config`.

---

### 5. `justfile` Updates

#### [MODIFY] [justfile](file:///home/srghma/projects/gemini-free-web-ai/justfile)
- Remove `dev`, `srv-dev`, `srv-start`, `srv-test`; update `all` and `test` accordingly.
- Add `backend-generate-ts`: `cd backend && lake build generate-ts && lake exe generate-ts ../shared`
- Add `backend-exe-server`: `cd backend && ./.lake/build/bin/server --port 5173 --static-dir ../frontend/build`
- Update `backend-lake-build-all` to include `TsJsonCodecExtra`, `ApiTypes`, `GenerateTs`, `generate-ts`.
- Update `build`:
  1. `just backend-generate-ts`
  2. `just ext-build`
  3. `just srv-build`
  4. `just backend-lake-build-all`
- Add `serve: build backend-exe-server`.

---

## Verification Plan

### Automated Tests
1. **Lean build, codegen, and module checks**:
   - `python3 backend/check-modules.py`
   - `cd backend && lake build Common RawExecute.Main TsJsonCodecExtra ApiTypes GenerateTs Server ServerSpec raw-execute generate-ts server server-spec`
   - `cd backend && lake exe generate-ts ../shared`
2. **Lean specs & smoke tests**:
   - `cd backend && lake exe ai-response-parser-spec && lake exe server-spec`
   - `cd backend && ./.lake/build/bin/raw-execute --dry-run --text ...`
3. **Extension & Frontend TypeScript checks/builds**:
   - `just ext-lint && just ext-test && just ext-build`
   - `just srv-check && just srv-lint && just srv-build`
4. **Full workflow**:
   - `just build`

### Manual Verification
1. Run `just serve` and confirm `http://127.0.0.1:5173` serves the static SvelteKit UI and `/ws` endpoint cleanly.
2. Open `http://127.0.0.1:5173` in a browser with the built Chrome extension:
   - Extension connects via `ws://127.0.0.1:5173/ws` (`Daemon Ready`).
   - Live turns stream via `GET /api/state?since=...` long-polling.
   - Code blocks execute/write via REST, active-task bar appears outside `LogsDrawer`, **Stop** cancels without submitting to AI while preserving captured stdout, and Phase 2 features (prompt queue, extract modal, dir autocomplete, `stopOnError`, `maxRpm` throttling, persistent settings) work end-to-end.
