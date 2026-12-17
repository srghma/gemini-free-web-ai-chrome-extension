# Implementation Plan: Lean `backend/Server` (`lean-tea`) + Shared `Common` Execution + Pure `TsJsonCodecExtra` + Static SvelteKit UI (Phase 1 & Phase 2)

## Goal Description

Replace the legacy Bun/TypeScript server (`frontend/src/cli.ts`, `frontend/src/lib/server/`, `frontend/tests/`) with the Lean 4 `backend/Server` powered by `lean-tea` (`LeanTea.Net.Server.serveConcurrent`, `LeanTea.Net.WebSocketServer`, `LeanTea.Net.Http`, `LeanTea.Net.SafePath`), unify AI-response command extraction/execution across `backend/RawExecute` and `backend/Server`, and simplify `Server.Queue` into a single global sequential FIFO queue:

- **Chrome Extension ↔ Lean Server**: RFC 6455 WebSocket on `ws://127.0.0.1:5173/ws` multiplexing multiple AI tabs (`aistudio`, `chatgpt`, `deepseek`, `qwen`).
- **Static SvelteKit Web UI ↔ Lean Server**: Plain HTTP REST API (`/api/*`) + long-polling `GET /api/state?since=<ver>` for low-latency live updates (streaming turns, running task output, execution results, logs, prompt queue).
- **Static Asset Serving**: `backend/Server` serves `frontend/build/` (built by `@sveltejs/adapter-static`) with SPA fallback to `index.html`.
- **Shared AI Command Execution (`Common` + `RawExecute` + `Server`)**:
  - Eliminate the duplicated, stringly-typed `Server.TaskKind` and the duplicated `RawExecute/Main.lean` command loop / `execCommand`.
  - Move `extractExecutableCommands`, `runToolCommand`, and `Formatter` into `Common` (`Common/CommandExec.lean`, `Common/Formatter.lean`), operating directly on `AiResponseParser.Command` / `ToolCommand` / `ExecutableByServerCodeLang` / `ValidFilePath` / `ValidMinutesDuration`.
  - Both `RawExecute` and `Server` call the same extraction, execution, and reply-formatting pipeline.
- **Single Global Sequential Queue (`Server.Queue`)**:
  - Remove `Mutability` (`readonly` vs `unknownOrKnownMutating`), `runningReadonly`, `takeReadonly`, and parallel task launching.
  - Execute all tasks in a single global FIFO sequence (`running : Option Nat`), guaranteeing deterministic ordering and eliminating concurrent `cwd`/file races.
- **Pure Compositional Codec-Driven TypeScript Codegen (`TsJsonCodecExtra` + `ApiTypes` + `generate-ts`)**:
  - Add `backend/TsJsonCodecExtra.lean` (and `backend/TsJsonCodecExtra/` submodules) extending `JsonCodec` with TypeScript schema AST metadata (`TsType`, `TsField`, `TsDecl`, `TsJsonCodec`, `TsJPropCodec`, `TsNamedCodec`) and pure macro helpers (`tsObjCodec`, `tsSumCodec`, `tsTaggedEventCodec`, `tsEnumCodec`) — no `@[ts_export]` attributes or `PersistentEnvExtension`.
  - Named codecs construct a `TsNamedCodec α` (holding both `codec : TsJsonCodec α` with `TsType.ref targetPath tsName` and `decl : TsDecl`), so `ApiTypes` exposes `allTsDecls : List TsDecl` as pure Lean values and `GenerateTs/Main.lean` renders `shared/{common,extension,frontend}/**/*.ts` directly without `Lean.importModules`.
- **Relocate Legacy `shared/` Helpers**: Move hand-written TS utilities (markdown/command parsing helpers) out of `shared/` into `frontend/src/lib/shared/` and `extension/src/shared/`, leaving `shared/` exclusively for git-tracked, `generate-ts`-generated wire types.
- **Build & Serve Workflow (`justfile`)**: Remove `just dev` (`srv-dev` / `srv-start` / `srv-test`). `just build` runs `generate-ts`, then builds `extension`, `frontend` static SPA, and `backend`; `just serve` runs `just build` followed by `just backend-exe-server`.
- **Phased Execution**:
  - **Phase 1**: Shared `Common.CommandExec` + `Common.Formatter` + `RawExecute` cleanup, single global sequential `Server.Queue`, pure `TsJsonCodecExtra` + `generate-ts`, `ApiTypes` (Phase 1 commands), `lean-tea` WS/HTTP/static server, **stop/cancel** running command without sending reply to AI, splitting active running-command bar from Execution Queue & Logs, relocating legacy `shared/` files, removing Bun/TS server, and `just build` / `just serve`.
  - **Phase 2**: Prompt queue (`enqueue`, `remove`, `update`, `clear`, `move`, `sendNow`, drain timer), `ExtractModal` (`plan-extract` & `apply-extract`), `PwdBar` directory autocomplete (`list-dirs`), persistent `$XDG_CONFIG_HOME/gemini-bridge/settings.json`, log rotation + raw WS / execution logs, per-tab sliding-window `maxRpm` throttling (default `15` RPM) on outgoing `submit_prompt` calls, and `stopOnError` + `maxRpm` configuration in `SettingsModal`.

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

## User Review Required

> [!IMPORTANT]
> **`shared/` ownership change**:
> - Hand-written TS utilities move to `frontend/src/lib/shared/` (for Svelte components) and `extension/src/shared/` (`toolCallSchemas.ts`, `toolCalls/jsonScan.ts`).
> - `shared/` holds **only** git-tracked TypeScript files generated by `lake exe generate-ts ../shared` (`shared/{common,extension,frontend}/**/*.ts`).

> [!NOTE]
> **Queue simplification**: `Server.Queue` and `ServerSpec` will remove `Mutability` (`readonly` vs `unknownOrKnownMutating`) and parallel task execution in favor of a single global sequential FIFO queue.

---

## Proposed Changes

### 1. Unify AI Command Execution across `Common`, `RawExecute`, and `Server`

#### [MODIFY] [Common/Exec.lean](file:///home/srghma/projects/gemini-free-web-ai/backend/Common/Exec.lean)
- Import `AiResponseParser.KnownCodeLanguages.Types` (provide `runCodeForLang (lang : ExecutableByServerCodeLang)` alongside `runCode (lang : String)` delegating via `ExecutableByServerCodeLang.fromFenceTag?`).
- Keep `runProcess`, `execCd`, `execWriteFile`, `execDeleteFile`, `resolvePath`, `normalizeFileContent`, `CancelToken`, `ExecResult`.

#### [NEW] [Common/CommandExec.lean](file:///home/srghma/projects/gemini-free-web-ai/backend/Common/CommandExec.lean)
Single shared execution module imported by both `RawExecute` and `Server`:
- `inductive ExtractedItem` (`command (cmd : AiResponseParser.ToolCommand)`, `unsupportedTool`, `parseError`).
- `def extractExecutableItems (res : AiResponseParser.ParseResult) : List ExtractedItem` — single canonical extraction of `.command cmd`, `.toolCalls cmds` (`.core` and `.ailib`), and errored segments.
- `def runCommand (cmd : AiResponseParser.Command) (cwd : System.FilePath) (cancelToken? : Option CancelToken := none) (dryRun : Bool := false) (onOut : Option (String → IO Unit) := none) (onErr : Option (String → IO Unit) := none) : IO (ExecResult × Option System.FilePath)` — executes `.cd`, `.write`, `.delete`, `.execute` (returning updated `cwd` on `.cd`), with `dryRun` support.
- `def runToolCommand (tc : AiResponseParser.ToolCommand) ...` — dispatches `.core cmd` to `runCommand` and handles `.ailib acmd` uniformly in one place.

#### [NEW] [Common/Formatter.lean](file:///home/srghma/projects/gemini-free-web-ai/backend/Common/Formatter.lean)
- Shared AI-reply formatter ported from `frontend/src/lib/server/formatter.ts`: ANSI stripping, output truncation, `PREVIOUS_<LANG>_OUTPUT` / `PREVIOUS_<LANG>_ERROR (status=...)` / `PREVIOUS_<LANG>_TIMEOUT`, silent success for `cd`/`write`/`delete`, and `groupReplies`.

#### [MODIFY] [Common.lean](file:///home/srghma/projects/gemini-free-web-ai/backend/Common.lean)
- Export `Common.Exec`, `Common.CommandExec`, `Common.Formatter`.

#### [MODIFY] [RawExecute/Main.lean](file:///home/srghma/projects/gemini-free-web-ai/backend/RawExecute/Main.lean)
- Remove duplicated `execCommand` and ad-hoc `parseResponse` loop.
- Call `Common.extractExecutableItems (parseResponse input)` and `Common.runToolCommand` sequentially with `cwdRef`, `dryRun`, `quiet`, `stopOnError`.

---

### 2. Pure `TsJsonCodecExtra` Library & `generate-ts` Executable

#### [NEW] [TsJsonCodecExtra.lean](file:///home/srghma/projects/gemini-free-web-ai/backend/TsJsonCodecExtra.lean) & `backend/TsJsonCodecExtra/`
Extends `JsonCodec` (`Codec.lean` + `JsonCodec/`) with pure compositional TypeScript schema metadata (zero attributes or environment extensions):
1. **`TsJsonCodecExtra/Schema.lean`**:
   - `TsType` (`string`, `number`, `boolean`, `null`, `unknown`, `literal (val : String)`, `array (elem : TsType)`, `nullable (inner : TsType)`, `union (members : List TsType)`, `object (fields : List TsField)`, `ref (relFile : String) (tsName : String)`).
   - `TsField` (`name : String`, `type : TsType`, `optional : Bool := false`).
   - `TsDecl` (`relFile : String`, `tsName : String`, `body : TsType`) — e.g. `relFile := "common/turn/types.ts"`, `tsName := "ExtractedTurn"`.
   - Pure renderer `renderTsFile (relFile : String) (decls : List TsDecl) : String` computing relative `import type { ... } from "..."` statements across files in `shared/` and emitting formatted `export interface` / `export type` blocks.
2. **`TsJsonCodecExtra/Codec.lean`**:
   - `structure TsJsonCodec (α : Type)` pairing `codec : JsonCodec.JsonCodec α` and `ts : TsType`.
   - `structure TsJPropCodec (valIn : Type) (valOut : Type := valIn)` pairing `prop : JsonCodec.JPropCodec valIn valOut` and `fields : List TsField`, with `Functor`, `Applicative` (`<$>`, `<*>`), and `~` (`getter ~ propCodec`) matching `JsonCodec`'s exact combinator syntax.
   - `structure TsNamedCodec (α : Type)` holding `decl : TsDecl` and `codec : TsJsonCodec α` (whose `.ts` is `TsType.ref decl.relFile decl.tsName`), created by a pure combinator `def named (relFile tsName : String) (c : TsJsonCodec α) : TsNamedCodec α`!
   - Primitives & combinators: `json`, `null`, `boolean`, `int`, `nat`, `number`, `string`, `literalStr`, `array`, `list`, `nullable`, `enumSum`, `firstOf`, `dimap`/`prismatic`, `prop`, `propOptional`, `propOptionalNull`, `propDefault`.
3. **`TsJsonCodecExtra/Constructors.lean`** (pure macros mirroring [JsonCodec/Constructors.lean](file:///home/srghma/projects/gemini-free-web-ai/backend/JsonCodec/Constructors.lean)):
   - `tsObjCodec`, `tsSumCodec`, `tsTaggedEventCodec` (for `"event"`/`"command"` discriminated objects), `tsEnumCodec`.

#### [NEW] [GenerateTs/Main.lean](file:///home/srghma/projects/gemini-free-web-ai/backend/GenerateTs/Main.lean)
- `[[lean_exe]] name = "generate-ts"` (`root = "GenerateTs.Main"`).
- Imports `ApiTypes` as a normal Lean module and runs purely on `ApiTypes.allTsDecls : List TsDecl`!
- Groups `TsDecl`s by `relFile` (`common/...`, `extension/<cmd>/{in,out}.ts`, `frontend/<cmd>/{in,out}.ts`), cleans stale `.ts` files under `shared/{common,extension,frontend}`, and writes rendered `.ts` files to `<outDir>/<relFile>`.

---

### 3. Typed Wire Protocol (`backend/ApiTypes/{Common,Extension,Frontend}/`)

Each module defines its types, `TsNamedCodec`(s), and `decls : List TsDecl` (composed into `ApiTypes.allTsDecls`), so `Server` uses `*.codec.codec` and `generate-ts` renders `*.decl`.

#### `backend/ApiTypes/Common/` (shared between Extension WS & Frontend REST)
- [NEW] `ApiTypes/Common/Turn/Types.lean` (`TurnType`, `TurnStatus`, `ExtractedCodeBlock`, `ExtractedTurn` → `common/turn/types.ts`)
- [NEW] `ApiTypes/Common/PreferenceVote/Types.lean` (`PreferenceSide`, `PreferenceOption`, `PreferenceVoteData` → `common/preference_vote/types.ts`)

#### `backend/ApiTypes/Extension/<Command>/{In,Out}.lean` (Extension ↔ Lean Server WS `/ws`)
Extension → Server (`In.lean`):
- [NEW] `ApiTypes/Extension/TabConnected/In.lean` (`extension/tab_connected/in.ts`)
- [NEW] `ApiTypes/Extension/TabChatUpdate/In.lean` (`extension/tab_chat_update/in.ts`, preserving absent vs explicit `null` `preferenceVote`)
- [NEW] `ApiTypes/Extension/TabDisconnected/In.lean` (`extension/tab_disconnected/in.ts`)
- [NEW] `ApiTypes/Extension/ExportChatJson/In.lean` (`extension/export_chat_json/in.ts`)
- [NEW] `ApiTypes/Extension/Envelope/In.lean` (`ExtensionWsIn` union discriminated by `"event"` → `extension/envelope/in.ts`)

Server → Extension (`Out.lean`):
- [NEW] `ApiTypes/Extension/StatusRunning/Out.lean` (`extension/status_running/out.ts`)
- [NEW] `ApiTypes/Extension/SubmitPrompt/Out.lean` (`extension/submit_prompt/out.ts`)
- [NEW] `ApiTypes/Extension/SelectVariant/Out.lean` (`extension/select_variant/out.ts`)
- [NEW] `ApiTypes/Extension/TriggerExport/Out.lean` (`extension/trigger_export/out.ts`)

#### `backend/ApiTypes/Frontend/<Command>/{In,Out}.lean` (SvelteKit UI ↔ Lean Server REST `/api/*`)
Phase 1 commands:
- [NEW] `ApiTypes/Frontend/GetState/{In,Out}.lean` (`GET /api/state?since=<ver>` → `frontend/get_state/{in,out}.ts`)
- [NEW] `ApiTypes/Frontend/SetCwd/{In,Out}.lean` (`POST /api/tabs/set-cwd`)
- [NEW] `ApiTypes/Frontend/SetAutoExecute/{In,Out}.lean` (`POST /api/tabs/set-auto-execute`)
- [NEW] `ApiTypes/Frontend/ExecuteBlock/{In,Out}.lean` (`POST /api/tabs/execute-block`)
- [NEW] `ApiTypes/Frontend/WriteBlock/{In,Out}.lean` (`POST /api/tabs/write-block`)
- [NEW] `ApiTypes/Frontend/RunTurnCommands/{In,Out}.lean` (`POST /api/tabs/run-turn-commands`)
- [NEW] `ApiTypes/Frontend/EditTurn/{In,Out}.lean` (`POST /api/tabs/edit-turn`)
- [NEW] `ApiTypes/Frontend/SelectVariant/{In,Out}.lean` (`POST /api/tabs/select-variant`)
- [NEW] `ApiTypes/Frontend/SubmitPrompt/{In,Out}.lean` (`POST /api/tabs/submit-prompt`)
- [NEW] `ApiTypes/Frontend/ExportTab/{In,Out}.lean` (`POST /api/tabs/export`)
- [NEW] `ApiTypes/Frontend/CancelTask/{In,Out}.lean` (`POST /api/tasks/cancel`)

Phase 2 commands:
- [NEW] `ApiTypes/Frontend/ListDirs/{In,Out}.lean` (`POST /api/fs/list-dirs`)
- [NEW] `ApiTypes/Frontend/PlanExtract/{In,Out}.lean` (`POST /api/fs/plan-extract`)
- [NEW] `ApiTypes/Frontend/ApplyExtract/{In,Out}.lean` (`POST /api/fs/apply-extract`)
- [NEW] `ApiTypes/Frontend/EnqueuePrompt/{In,Out}.lean` (`POST /api/prompt-queue/enqueue`)
- [NEW] `ApiTypes/Frontend/RemoveQueuedPrompt/{In,Out}.lean` (`POST /api/prompt-queue/remove`)
- [NEW] `ApiTypes/Frontend/UpdateQueuedPrompt/{In,Out}.lean` (`POST /api/prompt-queue/update`)
- [NEW] `ApiTypes/Frontend/ClearPromptQueue/{In,Out}.lean` (`POST /api/prompt-queue/clear`)
- [NEW] `ApiTypes/Frontend/MoveQueuedPrompt/{In,Out}.lean` (`POST /api/prompt-queue/move`)
- [NEW] `ApiTypes/Frontend/SendQueuedPromptNow/{In,Out}.lean` (`POST /api/prompt-queue/send-now`)
- [NEW] `ApiTypes/Frontend/SetServerConfig/{In,Out}.lean` (`POST /api/config`)

#### [NEW] [ApiTypes.lean](file:///home/srghma/projects/gemini-free-web-ai/backend/ApiTypes.lean)
Root barrel importing all `ApiTypes.{Common,Extension,Frontend}.*` modules and exporting `ApiTypes.allTsDecls : List TsDecl`.

---

### 4. Lean Build & Module Config (`backend/lakefile.toml`, `backend/check-modules.py`)

#### [MODIFY] [lakefile.toml](file:///home/srghma/projects/gemini-free-web-ai/backend/lakefile.toml)
- Add `[[lean_lib]] name = "TsJsonCodecExtra"`.
- Add `[[lean_lib]] name = "ApiTypes"`.
- Add `[[lean_exe]] name = "generate-ts"` (`root = "GenerateTs.Main"`).

#### [MODIFY] [check-modules.py](file:///home/srghma/projects/gemini-free-web-ai/backend/check-modules.py)
- Add `"TsJsonCodecExtra"`, `"ApiTypes"`, `"GenerateTs"`, and `"Server"` checks.

---

### 5. Lean Server (`backend/Server/`) Migration to `lean-tea` + Sequential Global Queue (Phase 1 + Phase 2)

Replace `Std.Http` with `LeanTea.Net.Server.serveConcurrent`, `LeanTea.Net.WebSocketServer`, `LeanTea.Net.Http`, and `LeanTea.Net.SafePath`.

#### Phase 1 Server Modules
- **[MODIFY] [Config.lean](file:///home/srghma/projects/gemini-free-web-ai/backend/Server/Config.lean)**: Add `--static-dir <path>` (default `../frontend/build`), `--exports-dir <path>` (default `../exports`), `--settings-path <path>` (override for `$XDG_CONFIG_HOME/gemini-bridge/settings.json`), and default `--max-rpm` to `15`.
- **[MODIFY] [Task.lean](file:///home/srghma/projects/gemini-free-web-ai/backend/Server/Task.lean)**:
  - **Delete `Mutability` and `TaskKind`**.
  - Store `cmd : AiResponseParser.ToolCommand` directly (plus `id`, `tabId`, `batchId`, `blockId?`, `action`, `autoSubmit`, `displayPath`).
- **[MODIFY] [Queue.lean](file:///home/srghma/projects/gemini-free-web-ai/backend/Server/Queue.lean)**:
  - **Single global sequential FIFO queue**:
    - `pending : Array Task`
    - `running : Option Nat := none`
    - `completed : Array TaskResult`
    - `schedule`: if `running.isNone` and `pending[0]? = some head`, pop `head` and set `running := some head.id`; otherwise return `none`.
    - `complete`: clears `running` when `running == some r.taskId` and pushes `r` onto `completed`.
    - Keep `cancelBatchPending` (`stopOnError`) and `isIdle := pending.isEmpty && running.isNone`.
- **[MODIFY] [Runner.lean](file:///home/srghma/projects/gemini-free-web-ai/backend/Server/Runner.lean) & [Worker.lean](file:///home/srghma/projects/gemini-free-web-ai/backend/Server/Worker.lean)**:
  - `Runner.runTask` delegates directly to `Common.runToolCommand task.cmd cwd (some cancelToken) false onOut onErr`.
  - `Worker.workerLoop` launches at most one task at a time from the sequential queue (`schedule`), updates `tab.cwd` if `.core (.cd _)` succeeds, streams `onOut` lines into `currentTask.tail` + `bumpVersion`, and handles `stopOnError` via `rt.stopOnError`.
- **[MODIFY] [State.lean](file:///home/srghma/projects/gemini-free-web-ai/backend/Server/State.lean)**:
  - Version counter + `IO.Promise Unit` waiter list (`bumpVersion`) for `GET /api/state?since=<ver>`.
  - `tabs`, `extSockets` (`LeanTea.Net.WebSocketServer.Conn`), `logs`, `codeResults`, `runningBlocks`, `currentTask`, `batchTrackers`, mutable `stopOnError : IO.Ref Bool` / `maxRpm : IO.Ref Nat`.
- **[NEW] [TabDispatch.lean](file:///home/srghma/projects/gemini-free-web-ai/backend/Server/TabDispatch.lean)**:
  - Uses `Common.extractExecutableItems (AiResponseParser.parseResponse ...)` to enqueue `.command` items onto the single global sequential queue.
  - Implements `mergeTabTurns`, `checkAndDispatchSettledTurns` (history marked handled on `tab_connected`), `dispatchCodeBlockExecution`, `dispatchCodeBlockWrite`, `dispatchTurnManualCommands`, `applyUserVariantChoice`.
- **[NEW] [WsRouter.lean](file:///home/srghma/projects/gemini-free-web-ai/backend/Server/WsRouter.lean)**:
  - Upgrade `/ws`, decode `ApiTypes.Extension.Envelope.In`, handle `tab_connected`, `tab_chat_update`, `export_chat_json`, `tab_disconnected`, clean up on close/EOF, and send `ApiTypes.Extension.*.Out` frames.
- **[MODIFY] [Http.lean](file:///home/srghma/projects/gemini-free-web-ai/backend/Server/Http.lean)**:
  - `GET /health`, long-poll `GET /api/state?since=<ver>` (25s timeout), Phase 1 `POST /api/*` routes, **Stop/Cancel** (`POST /api/tasks/cancel`: cancels token, preserves captured `stdout`/`stderr` in `codeResults[blockId]` with `cancelled := true`, clears `runningBlocks`, suppresses sending reply to AI, continues global queue), and `SafePath.under` static file serving + `index.html` SPA fallback.
- **[MODIFY] [Main.lean](file:///home/srghma/projects/gemini-free-web-ai/backend/Server/Main.lean) & [Server.lean](file:///home/srghma/projects/gemini-free-web-ai/backend/Server.lean)**:
  - Use `LeanTea.Net.Server.serveConcurrent`, PID lock, and `workerLoop`.

#### Phase 2 Server Modules
- **[NEW] [Settings.lean](file:///home/srghma/projects/gemini-free-web-ai/backend/Server/Settings.lean)**: Load/patch/persist `$XDG_CONFIG_HOME/gemini-bridge/settings.json` (`autoExecute`, `cwd`, `stopOnError`, `maxRpm = 15`, `promptQueue`, `logRotation`).
- **[NEW] [Logger.lean](file:///home/srghma/projects/gemini-free-web-ai/backend/Server/Logger.lean)**: `bridge_execution.log` and `bridge_websocket_raw.log` writing with size/line rotation (`maxLines`, `maxChars`, `maxBackups`) and output truncation/saving.
- **[NEW] [FsOps.lean](file:///home/srghma/projects/gemini-free-web-ai/backend/Server/FsOps.lean)**: `listDirectories` (`POST /api/fs/list-dirs`), `planWriteFiles` (`POST /api/fs/plan-extract`), `applyWriteFiles` (`POST /api/fs/apply-extract`).
- **[NEW] [RateLimiter.lean](file:///home/srghma/projects/gemini-free-web-ai/backend/Server/RateLimiter.lean)**: Per-tab sliding-window 60s rate limiter enforcing `maxRpm` (default `15`) on outgoing `submit_prompt` calls (auto-replies & prompt-queue drains).
- **[NEW] [PromptQueue.lean](file:///home/srghma/projects/gemini-free-web-ai/backend/Server/PromptQueue.lean)**: `enqueue`, `remove`, `update`, `clear`, `move`, `sendNow`, `decideQueueDrain` (`autoSend`, `onlyIfNoCommands`, `combineAll`, `delayMs`, `pauseOnError`), delayed drain task per `tabId`, gated through `RateLimiter`.
- **[MODIFY] [Http.lean](file:///home/srghma/projects/gemini-free-web-ai/backend/Server/Http.lean)**: Wire Phase 2 routes (`/api/fs/*`, `/api/prompt-queue/*`, `/api/config`).

---

### 6. Relocate Legacy `shared/`, Delete Bun/TS Server, Update Frontend & Extension

#### [MOVE] Relocate hand-written `shared/` helpers
- Move `frontend`-used helpers (`commandParser.ts`, `langDetect.ts`, `mdExtractor.ts`, `responseBlocks.ts`, `toolCallMapper.ts`, `toolCalls.ts`, `toolCalls/*`, `types.ts`, `xmlProtocol.ts`) into `frontend/src/lib/shared/`, importing generated wire DTOs from `shared/{common,frontend}/`.
- Move `extension`-used helpers (`toolCallSchemas.ts`, `toolCalls/jsonScan.ts`) into `extension/src/shared/`.
- Update imports across `frontend/src/`, `frontend/tsconfig.json`, `extension/src/`, `extension/aistudio-select-system-instruction-on-enter-chrome-extension-src/`, and `extension/tsconfig.json`.
- Update `extension/src/ws/client.ts` & `extension/src/content.ts` to type WS payloads using generated `shared/extension/...` and `shared/common/...`.

#### [DELETE] Remove Legacy Bun/TS Server & Hand-written `shared/`
- Delete `frontend/src/cli.ts`, `frontend/src/lib/server/` (17 files), `frontend/tests/` (6 tests), `frontend/server/`.
- Remove old hand-written files from `shared/`, leaving only git-tracked generated `shared/{common,extension,frontend}/`.

#### [MODIFY] [frontend/vite.config.ts](file:///home/srghma/projects/gemini-free-web-ai/frontend/vite.config.ts)
- Remove `geminiBridgeDevPlugin()` and WS proxy rules; keep `tailwindcss()`, `sveltekit({ adapter: adapter({ fallback: "index.html" }) })`, and `@core` alias.

#### [MODIFY] [frontend/src/lib/ui/bridge.svelte.ts](file:///home/srghma/projects/gemini-free-web-ai/frontend/src/lib/ui/bridge.svelte.ts)
- Replace `WebSocket` (`/ui`) with `fetch` + `AbortController` long-polling loop on `GET /api/state?since=${this.stateVersion}`.
- Wire all Phase 1 & Phase 2 actions to REST endpoints typed with `shared/frontend/*/in` and `shared/frontend/*/out`, including `cancelTask(taskId?, blockId?)` and `setServerConfig` (`stopOnError`, `maxRpm`, `promptQueue`, `logRotation`).

#### [MODIFY] UI Components ([LogsDrawer.svelte](file:///home/srghma/projects/gemini-free-web-ai/frontend/src/lib/components/LogsDrawer.svelte), [CodeBlockCard.svelte](file:///home/srghma/projects/gemini-free-web-ai/frontend/src/lib/components/CodeBlockCard.svelte), [SettingsModal.svelte](file:///home/srghma/projects/gemini-free-web-ai/frontend/src/lib/components/SettingsModal.svelte), [+page.svelte](file:///home/srghma/projects/gemini-free-web-ai/frontend/src/routes/+page.svelte))
- **Split active running command from Execution Queue & Logs**: Move `"Running <LANG> (idx/total)"` + live tail + **Stop** button out of `LogsDrawer.svelte` into a dedicated active-task bar in `+page.svelte`.
- **Stop/Cancel button**: Add Stop button on running `CodeBlockCard`s and the active-task bar calling `bridge.cancelTask(...)`.
- **SettingsModal**: Add controls for `stopOnError` (stop mutating batch on failure) and `maxRpm` (per-tab max AI requests/min, default `15`) backed by `POST /api/config`.

---

### 7. `justfile` Updates

#### [MODIFY] [justfile](file:///home/srghma/projects/gemini-free-web-ai/justfile)
- Remove `dev`, `srv-dev`, `srv-start`, `srv-test` (and update `all` / `test`).
- Add `backend-generate-ts`: `cd backend && lake build generate-ts && lake exe generate-ts ../shared`
- Add `backend-exe-server`: `cd backend && ./.lake/build/bin/server --port 5173 --static-dir ../frontend/build`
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
2. **Lean unit & integration tests (`ServerSpec` + `RawExecute` smoke test)**:
   - `TsJsonCodecExtra` + `ApiTypes` `JsonCodec` round-trip & emitted TS type assertions (`Common`, `Extension`, `Frontend`).
   - `Server.Queue` sequential global FIFO scheduling (`schedule` launches at most 1 when `running.isNone`), `stopOnError` (`cancelBatchPending`), and task cancel preserving captured `stdout` without auto-submitting.
   - `Common.CommandExec` extraction & execution tests (verifying shared execution + `dryRun` + `cd` cwd tracking used by both `raw-execute` and `server`).
   - `Server.PromptQueue`, `Server.Settings`, `Server.FsOps`, and `Server.RateLimiter` (per-tab sliding-window `maxRpm = 15`).
   - Live `LeanTea.Net.Server.serveConcurrent` HTTP + WebSocket test: `/ws` `tab_connected` + `tab_chat_update`, `GET /api/state?since=...` long-poll wakeup, `POST /api/tabs/execute-block`, `POST /api/tasks/cancel`, Phase 2 REST endpoints, and static serving + SPA `index.html` fallback.
   - Run: `cd backend && lake exe ai-response-parser-spec && lake exe server-spec` and smoke-test `lake exe raw-execute --dry-run --text ...`.
3. **Extension & Frontend TypeScript checks/builds**:
   - `just ext-lint && just ext-test && just ext-build`
   - `just srv-check && just srv-lint && just srv-build`

### Manual Verification
1. Run `just serve` and confirm `generate-ts`, `ext-build`, `srv-build`, `backend-lake-build-all`, and `server` on `http://127.0.0.1:5173` succeed cleanly.
2. Open `http://127.0.0.1:5173` in a browser and test AI Studio / ChatGPT with the built Chrome extension:
   - Extension connects via `ws://127.0.0.1:5173/ws` (`Daemon Ready`).
   - Live turns stream via `GET /api/state?since=...` long-polling.
   - Code blocks execute/write via REST, running indicator appears outside `LogsDrawer`, **Stop** cancels without submitting to AI while keeping captured stdout, and Phase 2 features (prompt queue, extract modal, dir autocomplete, `stopOnError`, `maxRpm` throttling, persistent settings) operate end-to-end.
