app is an extension that connects ai responses to server and user also has web ui (sveltekit) to control ai's
before the frontend was a sveltekit server and web and shared-old contained the typescript implemented parser for parsing ai responses (which were sent to it from extension that subscribes to xhr when e.g. user opens chat.deepseek.com)

but now we rewrote parser to lean (~/projects/gemini-free-web-ai/backend/AiResponseParser and ~/projects/gemini-free-web-ai/backend/AiResponseParserSpec are finished, though need to fix rn bc files were moved)

~/projects/gemini-free-web-ai/backend/RawExecute is a stub dir - we should rewrite backend/RawExecute/ai-execute into lean (this is cli app, user gives path to md file with ai generated response and cli app uses parser ~/projects/gemini-free-web-ai/backend/AiResponseParser to parse on commands to execute and generates same response as one that is sent by server to extension & web , but printed to stdout ,e.g.  WRITE commands are executed)

backend/GenerateGoogleAiFunctions is stub dir too - the backend/GenerateGoogleAiFunctions/gen-google-ai-functions.ts should be rewritten to lean (generates json file with api of supported funcs, this json later is used by extension/aistudio-select-system-instruction-on-enter-chrome-extension-src extension to enable "function calling" in aistudio


both these files should be ported and removed

~/projects/gemini-free-web-ai/shared-old should be removed too (probably already can be removed safely)

the server part of /home/srghma/projects/gemini-free-web-ai/frontend should be ported to lean too into ~/projects/gemini-free-web-ai/backend/Server (Std.Http should be used to setup openapi like server) . the /home/srghma/projects/gemini-free-web-ai/frontend should leave only web part , which will use rest requests to talk with ~/projects/gemini-free-web-ai/backend/Server . /home/srghma/projects/gemini-free-web-ai/core and /home/srghma/projects/gemini-free-web-ai/core-valibot are not removed bc /home/srghma/projects/gemini-free-web-ai/core is already used for web frontend and /home/srghma/projects/gemini-free-web-ai/core-valibot will maybe be used

only one ~/projects/gemini-free-web-ai/backend/Server may be able to run on one machine (use file based pid), Server should have a queue of tasks which are running , tasks may be readonly or unknownOrKnownMutating (readonly can be executed in parallel , but unknownOrKnownMutating - only in sequence, per task per whole queue/machine at time, responses are returned in order matching request, errors are printed to ai (partial or not), one failed unknownOrKnownMutating should or should not stop next-coming tasks (from ai generated response) to execute (this should be configurable in web ui or using -- switches in backend/RawExecute)



therefore there should be 3 exe in ~/projects/gemini-free-web-ai/backend/lakefile.toml implemented in this order from easiest to hardest : generate-google-ai-functions -> raw-execute -> server

all ts tests and ts files which replaced by lean should be removed

Also:

1. add ability to stop commands that are running. if stopped - dont send response to ui (thought continue the queue), in ui under the code just what stdout was captured

2. rn in web ui can see code that rn is executing (e.g. "Running PYTHON (1/1)") in "Execution Queue & Logs" - this should be split in ui

3. add ability to configure max n of requests per minute to implement throttling (TODO: analyze default, which should be max per all supported ai's)

## Completed
1. **Fixed `backend/lakefile.toml` & `AiResponseParserSpec`**:
   - Renamed `LeanServerParserModel` / `LeanServerParserModelSpec` to `AiResponseParser` / `AiResponseParserSpec` across `backend/`.
   - Updated golden path in `backend/AiResponseParserSpec/Golden/Utils.lean` to `AiResponseParserSpec/Golden/golden`.
   - `cd backend && lake exe ai-response-parser-spec` passes **116/116** tests.
2. **Executable 1 — `generate-google-ai-functions`**:
   - Implemented `backend/GenerateGoogleAiFunctions/Main.lean` and added `[[lean_exe]] name = "generate-google-ai-functions"` to `backend/lakefile.toml`.
   - Updated `justfile` (`gen-functions`) and removed `backend/GenerateGoogleAiFunctions/gen-google-ai-functions.ts`.
3. **Executable 2 — `raw-execute`**:
   - Implemented `backend/RawExecute/Main.lean` using `AiResponseParser.parseResponse` (supports `--text`, `--dir`, `--dry-run`, `--quiet`, `--stop-on-error`, stdin, file input).
   - Added `[[lean_exe]] name = "raw-execute"` to `backend/lakefile.toml`, built and smoke-tested.
   - Removed `backend/RawExecute/ai-execute`.
4. **Cleanup**:
   - Removed replaced TS tests (`ai-execute-cli.test.ts`, `commandParser.test.ts`, `golden.test.ts`, `mdExtractor.test.ts`, `toolCalls.test.ts`); `shared-old/` was already gone.

## Remaining Plan (for next chat)
1. **Executable 3 — `backend/Server` (`[[lean_exe]] name = "server"`)**:
   - Port `frontend/src/lib/server/*` to Lean 4 using `Std.Http` (or `Std.Internal.Http`) in `backend/Server/`.
   - Enforce single-instance per machine via file-based PID lock.
   - Implement task queue with concurrency rules:
     - `readonly` tasks can run in parallel.
     - `unknownOrKnownMutating` tasks run strictly sequentially (per queue/machine).
     - Responses returned in request order; errors reported to AI; configurable whether a failed `unknownOrKnownMutating` task stops subsequent tasks.
   - Add **stop/cancel** support for running commands: if stopped, do not send response to UI (continue queue), and keep captured stdout in UI under the code block.
2. **Frontend & Extension**:
   - Strip `frontend/src/lib/server/` and remaining server-side TS tests (`fsOps.test.ts`, `logger.test.ts`, `promptQueue.test.ts`, `runner.test.ts`, `settings.test.ts`, `state.test.ts`) once `backend/Server` is live.
   - Update `frontend/` web UI to communicate with `backend/Server` via REST/WS.
   - Split the currently running command indicator (e.g. `"Running PYTHON (1/1)"`) from `"Execution Queue & Logs"` in the web UI.
