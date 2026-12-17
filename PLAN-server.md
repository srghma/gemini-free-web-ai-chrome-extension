# Implementation Plan: Server `ChatsState` + WebSocket Subscriptions (`/ui` & `/ws`), Server-Only Parsing, and `PersistedDefaultSettings`

## Goal Description

1. **WebSocket Subscription Architecture (`server <-> frontend` on `/ui` & `server <-> extension` on `/ws`)**:
   - Replace `GET /api/state?since=...` long-polling and `/api/*` REST endpoints with a typed WebSocket subscription protocol on `/ui` (alongside the existing `/ws` WebSocket for the Chrome extension).
   - The Lean server is the **single source of truth**, holding `ChatsState`:
     - `settings : PersistedDefaultSettings`
     - `chats : Std.HashMap String ChatSession` (with `createdAt` so the frontend displays chats ordered by creation time, oldest on the left)
     - `currentTask`, `logs`, `codeResults`, `runningBlockIds`, `queueDepth`, `tasksCompleted`, `tasksFailed`
   - **Subscription / Push-Delta model** (custom-rolled GraphQL-subscription style):
     - On `/ui` connect, `server -> frontend` sends `chats_state_snapshot` (initial `ChatsState`).
     - Whenever any part of `ChatsState` changes (from extension `/ws`, command runner, prompt queue, or UI action), `server -> frontend` pushes targeted incremental update messages (`chat_created`, `chat_updated`, `chat_removed`, `turn_upserted`, `settings_updated`, `task_updated`, `log_appended`, `code_result_updated`, `dirs_result`, `cwd_result`, `extract_plan`, `extract_applied`) so the frontend updates its local mirror of `ChatsState`.
     - `frontend -> server` sends user actions over `/ui` (`submit_prompt`, `execute_block`, `write_block`, `run_turn_commands`, `cancel_task`, `set_cwd`, `set_auto_execute`, `set_server_config`, `plan_extract`, `apply_extract`, `list_dirs`, `prompt_queue_*`, `edit_turn`, `select_variant`, `export_tab`).
   - HTTP server continues to serve static `frontend/build/` (SPA fallback to `index.html`) and `GET /health`.

2. **Server-Side Parsing Only (Remove `frontend/src/lib/shared/` & `allowEmptyLangExecute`)**:
   - Delete all duplicated TypeScript AI response parsers in `frontend/src/lib/shared/` (`commandParser.ts`, `langDetect.ts`, `mdExtractor.ts`, `responseBlocks.ts`, `toolCallMapper.ts`, `toolCalls.ts`, `toolCalls/*`, `xmlProtocol.ts`, `types.ts`).
   - Remove `allowEmptyLangExecute` from `uiConfig` and `SettingsModal.svelte`; rely solely on `AiResponseParser`'s canonical rules.
   - The extension sends raw turns/markdown (from DOM or XHR) to `/ws`; the Lean server parses every turn via `AiResponseParser.parseResponse`, executes automatically if `autoExecute` is enabled, and projects `ParsedTurnSegmentDto`s (`prose`, `code`, `command`, `tool_calls`, `ignore_prev`) + `batchCommandCount` + `extractableFileCount` into `ChatsState` for the dumb frontend to render.

3. **`PersistedDefaultSettings` & CLI Cleanup**:
   - Rename `Server.PersistedSettings` → `Server.PersistedDefaultSettings` (and `PersistedSettingsPatch` → `PersistedDefaultSettingsPatch`).
   - Remove `--stop-on-error` and `--max-rpm` from `Server.Config` (`CliArgs`, `ServerConfig`, `parseCli`, `printUsage`), since settings managed via `settings.json` and the web UI Settings modal should not be CLI flags.

```mermaid
flowchart TB
    Ext["Chrome Extension<br/>(DOM / XHR capture only)"] <-->|"WS /ws<br/>(ExtensionWsIn / ExtensionWsOut)"| Srv["Lean Server<br/>(ChatsState + AiResponseParser + Queue)"]
    Srv -->|"WS /ui push<br/>(snapshot + incremental deltas)"| UI["Dumb SvelteKit Frontend<br/>(local ChatsState mirror)"]
    UI -->|"WS /ui commands<br/>(submit_prompt, run, write, cancel, config...)"| Srv
    UI -->|"Static GET /*"| Srv
```

---

## User Review Required

> [!IMPORTANT]
> **Transport shift for Frontend**: `GET /api/state` long-polling and `POST /api/*` routes are replaced by WebSocket `/ui` (`FrontendWsIn` / `FrontendWsOut` in `ApiTypes/Frontend/Envelope/`), matching the `/ws` extension architecture.

> [!IMPORTANT]
> **Deletion of `frontend/src/lib/shared/` & `allowEmptyLangExecute`**: All 13 TypeScript parser/type files in `frontend/src/lib/shared/` will be deleted, and `allowEmptyLangExecute` will be removed in favor of `AiResponseParser`'s canonical rules.

---

## Proposed Changes

### 1. `PersistedDefaultSettings` & CLI Cleanup (`backend/Server/`)

#### [MODIFY] [Server/Config.lean](file:///home/srghma/projects/gemini-free-web-ai/backend/Server/Config.lean)
- Remove `stopOnError` and `maxRpm` from `CliArgs` and `ServerConfig`.
- Remove `--stop-on-error`, `--max-rpm`, `--max-rpm=` from `parseCli` and `printUsage`.

#### [MODIFY] [Server/Settings.lean](file:///home/srghma/projects/gemini-free-web-ai/backend/Server/Settings.lean)
- Rename `PersistedSettings` → `PersistedDefaultSettings` and `PersistedSettingsPatch` → `PersistedDefaultSettingsPatch`.
- Update `defaultSettings (fallbackCwd : String) : PersistedDefaultSettings`, `decodeSettings`, `encodeSettings`, `loadSettings`, `saveSettingsFile`, `patchAndSaveSettings` to use `PersistedDefaultSettings` defaults (`stopOnError := false`, `maxRpm := 15`).

#### [MODIFY] [Server/Main.lean](file:///home/srghma/projects/gemini-free-web-ai/backend/Server/Main.lean) & [ServerSpec/Spec.lean](file:///home/srghma/projects/gemini-free-web-ai/backend/ServerSpec/Spec.lean)
- Update references to `PersistedDefaultSettings` and remove `cfg.stopOnError` / `cfg.maxRpm`.

---

### 2. `ChatsState`, Parsed Segments, & `/ui` WebSocket Protocol (`backend/ApiTypes/` & `backend/Server/`)

#### [MODIFY] [ApiTypes/Common/Turn/Types.lean](file:///home/srghma/projects/gemini-free-web-ai/backend/ApiTypes/Common/Turn/Types.lean) & [ApiTypes/Frontend/GetState/Out.lean](file:///home/srghma/projects/gemini-free-web-ai/backend/ApiTypes/Frontend/GetState/Out.lean)
- Add `ParsedSegmentKind` (`"prose" | "code" | "command" | "tool_calls" | "ignore_prev"`) and `ParsedTurnSegmentDto` (`id`, `kind`, `text`, `language`, `detectedPath?`, `execLang?`, `toolCommandCount`, `isBatchExecutable`).
- Add `createdAt : Nat` (monotonic creation timestamp/seq) and `parsedTurns : Array ParsedTurnDto` (each with `turnId`, `segments`, `batchCommandCount`, `extractableFileCount`) to `TabSessionDto` (renamed/aliased as `ChatSessionDto` in `ChatsState`).

#### [NEW] `ApiTypes/Frontend/Envelope/In.lean` & `ApiTypes/Frontend/Envelope/Out.lean`
- **`FrontendWsIn`** (discriminated by `"command"`):
  - `submit_prompt`, `execute_block`, `write_block`, `run_turn_commands`, `cancel_task`, `set_cwd`, `set_auto_execute`, `set_server_config`, `plan_extract` (`{ tabId, turnId }`), `apply_extract`, `list_dirs`, `edit_turn`, `select_variant`, `export_tab`, `enqueue_prompt`, `remove_queued_prompt`, `update_queued_prompt`, `clear_prompt_queue`, `move_queued_prompt`, `send_queued_prompt_now`.
- **`FrontendWsOut`** (discriminated by `"event"`):
  - `chats_state_snapshot` (initial full `ChatsState` on `/ui` connect)
  - Incremental state subscription events:
    - `chat_created` (`chat : TabSessionDto`)
    - `chat_updated` (`chat : TabSessionDto`)
    - `chat_removed` (`tabId : String`)
    - `settings_updated` (`serverConfig : ServerConfigDto`)
    - `task_updated` (`currentTask : Option ActiveTaskDto`, `queueDepth`, `tasksCompleted`, `tasksFailed`, `runningBlockIds`)
    - `log_appended` (`entry : LogEntryDto`)
    - `code_result_updated` (`result : CodeBlockResultDto`)
  - Request-scoped push responses:
    - `dirs_result`, `cwd_result`, `extract_plan`, `extract_applied`

#### [MODIFY] [Server/State.lean](file:///home/srghma/projects/gemini-free-web-ai/backend/Server/State.lean), [Server/TabDispatch.lean](file:///home/srghma/projects/gemini-free-web-ai/backend/Server/TabDispatch.lean), [Server/WsRouter.lean](file:///home/srghma/projects/gemini-free-web-ai/backend/Server/WsRouter.lean), [Server/Http.lean](file:///home/srghma/projects/gemini-free-web-ai/backend/Server/Http.lean)
- Store `chats : Std.HashMap String TabState` (with `createdAt`) and `uiSockets : List LeanTea.Net.WebSocketServer.Conn` in `RuntimeState`.
- Add `broadcastUiEvent (rt : RuntimeState) (ev : FrontendWsOut)` helper.
- Implement `parseTurnToDto (turn : ExtractedTurn) : ParsedTurnDto` using `AiResponseParser.parseResponse` so the server is the sole parser.
- Handle `/ui` WebSocket upgrade & `FrontendWsIn` dispatch in `WsRouter.lean` (or `UiWsRouter.lean`), pushing incremental `FrontendWsOut` events on every mutation from `/ws`, `/ui`, `Worker`, and `PromptQueue`.
- Simplify `Http.lean` to `GET /health`, `/ws`, `/ui`, and static SPA serving (`SafePath.under` + `index.html` fallback).

---

### 3. Dumb Frontend & Deletion of `frontend/src/lib/shared/`

#### [DELETE] `frontend/src/lib/shared/`
Delete all 13 files: `commandParser.ts`, `langDetect.ts`, `mdExtractor.ts`, `responseBlocks.ts`, `toolCallMapper.ts`, `toolCalls.ts`, `toolCalls/*`, `xmlProtocol.ts`, `types.ts`.

#### [MODIFY] [frontend/src/lib/ui/bridge.svelte.ts](file:///home/srghma/projects/gemini-free-web-ai/frontend/src/lib/ui/bridge.svelte.ts)
- Connect via WebSocket to `/ui` (`ws://.../ui` or `wss://.../ui`) with auto-reconnect.
- Maintain local `ChatsState` mirror (`chats` sorted by `createdAt` ascending, `serverConfig`, `currentTask`, `logs`, `codeResults`, `runningBlocks`).
- Apply `chats_state_snapshot` and all incremental `FrontendWsOut` delta events to the local state.
- Send all user actions as `FrontendWsIn` frames over `/ui` WS.

#### [MODIFY] [frontend/src/lib/ui/markdown.ts](file:///home/srghma/projects/gemini-free-web-ai/frontend/src/lib/ui/markdown.ts), [uiConfig.svelte.ts](file:///home/srghma/projects/gemini-free-web-ai/frontend/src/lib/ui/uiConfig.svelte.ts), [TurnCard.svelte](file:///home/srghma/projects/gemini-free-web-ai/frontend/src/lib/components/TurnCard.svelte), [CodeBlockCard.svelte](file:///home/srghma/projects/gemini-free-web-ai/frontend/src/lib/components/CodeBlockCard.svelte), [SettingsModal.svelte](file:///home/srghma/projects/gemini-free-web-ai/frontend/src/lib/components/SettingsModal.svelte), [+page.svelte](file:///home/srghma/projects/gemini-free-web-ai/frontend/src/routes/+page.svelte), [TopBar.svelte](file:///home/srghma/projects/gemini-free-web-ai/frontend/src/lib/components/TopBar.svelte), [LogsDrawer.svelte](file:///home/srghma/projects/gemini-free-web-ai/frontend/src/lib/components/LogsDrawer.svelte), [PromptComposer.svelte](file:///home/srghma/projects/gemini-free-web-ai/frontend/src/lib/components/PromptComposer.svelte), [PreferenceVoteCard.svelte](file:///home/srghma/projects/gemini-free-web-ai/frontend/src/lib/components/PreferenceVoteCard.svelte)
- Import all DTO types from `../../../../shared/...`.
- Remove `allowEmptyLangExecute` from `uiConfig.svelte.ts` and `SettingsModal.svelte`.
- Render `parsedTurn.segments` directly in `TurnCard.svelte` & `CodeBlockCard.svelte` with zero client-side AI response parsing.
- Order tabs in `TopBar.svelte` by `createdAt` (oldest on the left).

---

## Verification Plan

### Automated Tests
1. `just backend-generate-ts` — regenerate `shared/` TS wire types (`FrontendWsIn`, `FrontendWsOut`, `ParsedTurnSegmentDto`, etc.).
2. `python3 backend/check-modules.py` — verify all Lean modules with 0 dead files.
3. `just backend-lake-build-all && just backend-test` — verify `AiResponseParserSpec` and `ServerSpec` (including `PersistedDefaultSettings`, `Config` CLI args, `AiResponseParser` turn projection, and live `/ws` + `/ui` WebSocket subscription E2E tests).
4. `just ext-lint && just ext-test && just ext-build` — verify Chrome extension.
5. `just srv-check && just srv-lint && just srv-build` — verify dumb SvelteKit frontend builds cleanly with `frontend/src/lib/shared/` deleted.

### Manual Verification
1. Run `just serve` and open `http://127.0.0.1:5173`.
2. Connect an AI tab with the Chrome extension: confirm `chat_created` / `chat_updated` WS subscription events stream live to the UI, tabs stay ordered oldest-left, parsed code/command blocks render from server state, `Run` / `Write` / `Extract` / `Stop` / `PromptQueue` / `SettingsModal` work over `/ui` WS, and `settings.json` persists `PersistedDefaultSettings`.
