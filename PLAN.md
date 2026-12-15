 gemini-free-web-ai  lez . --recurse --color=never --icons=never --json --git-ignore | lez-compact
./: build-server-vendor.js, google-ai-functions.json, justfile, PLAN-support-web-search.md, PLAN.md, README.md, system-instruction.md, system-instruction2.md, system-instruction3-to-qwen.md
  @types/
  backend/: AiResponseParser.lean, lake-manifest.json, lakefile.toml, lean-toolchain, README.md
    RawExecute/: ai-execute
    AiResponseParser/: AilibCommand.lean, CommandParser.lean, JsonToolProviders.lean, LangDetect.lean, LenientJson.lean, Lexer.lean, MdExtractor.lean, MultilineCodeBlocks.lean, ParseItExtra.lean, StringUtils.lean, ToolCallMapper.lean, Types.lean, TypesToString.lean, ValidFilePath.lean, ValidMinutesDuration.lean
      KnownCodeLanguages/: FromToFence.lean, LexSpec.lean, Types.lean
      Lexer/: Attrs.lean, Directives.lean, Fences.lean, ToolCalls.lean, Types.lean, XmlBlocks.lean
    AiResponseParserSpec/: Main.lean
      Golden/: golden-input-expected-collect.py, Spec.lean, Utils.lean
        golden/
          autoexec-mixed-python-bash/: expected, input
          autoexec-single-bash-ailib/: expected, input
          autoexec-single-python-ailib/: expected, input
          autoexec-single-python-no-ailib/: expected, input
          autoexec-two-python-ailib/: expected, input
          autoexec-untagged-ailib/: expected, input
          cd-write-delete-ignore-prev/: expected, input
          cli-cd-before-write/: expected, input
          cli-execute-bash/: expected, input
          cli-just-prose/: expected, input
          cli-toolcalls-write-and-bash/: expected, input
          cli-write-hello/: expected, input
          cli-xml-bash-detected/: expected, input
          cli-xml-fenced-write-and-exec/: expected, input
          cli-xml-fenceless-write-and-exec/: expected, input
          codeblock-auto-exec-ailib/: expected, input
          codeblock-empty/: expected, input
          codeblock-single-line/: expected, input
          codeblock-unterminated/: expected, input
          codeblock-with-execute/: expected, input
          comment-path-detection/: expected, input
          crlf-newlines/: expected, input
          deepseek-dsml/: expected, input
          empty-input/: expected, input
          escape-xml-codeblock/: expected, input
          escape-xml-doc-fence-ignored/: expected, input
          escape-xml-fenced/: expected, input
          escape-xml-inline-close/: expected, input
          escape-xml-inner-preserved/: expected, input
          escape-xml-markdown-execute/: expected, input
          escape-xml-multi-inline/: expected, input
          escape-xml-multi-separate/: expected, input
          escape-xml-prose-untouched/: expected, input
          escape-xml-single/: expected, input
          escape-xml-write-delete-cd/: expected, input
          execute-bash/: expected, input
          execute-default-timeout/: expected, input
          execute-python-with-id/: expected, input
          explicit-execute-with-optional-script/: expected, input
          ignore-commands-in-md-fence/: expected, input
          ignore-prev-pending-write/: expected, input
          md-extractor-banners-and-labels/: expected, input
          md-extractor-headings-and-write/: expected, input
          prompt-queue-execute-python/: expected, input
          prompt-queue-prose-done/: expected, input
          standalone-scripts-manual-only/: expected, input
          summary-json-note-plus-ailib/: expected, input
          toolcalls-ailib-alias/: expected, input
          toolcalls-anthropic-content-array/: expected, input
          toolcalls-anthropic-single/: expected, input
          toolcalls-anthropic-xml-antml/: expected, input
          toolcalls-anthropic-xml-bare-invoke/: expected, input
          toolcalls-anthropic-xml-function-calls/: expected, input
          toolcalls-anthropic-xml-tool-use/: expected, input
          toolcalls-bash/: expected, input
          toolcalls-deepseek-v3-prose-and-json/: expected, input
          toolcalls-deepseek-v3-wrapped/: expected, input
          toolcalls-deepseek-v31-bare/: expected, input
          toolcalls-dsml/: expected, input
          toolcalls-extra-agentic/: expected, input
          toolcalls-fenced-empty/: expected, input
          toolcalls-fenced-malformed-json/: expected, input
          toolcalls-fenced-truncated/: expected, input
          toolcalls-fenceless-array/: expected, input
          toolcalls-gemini-candidates/: expected, input
          toolcalls-gemini-direct/: expected, input
          toolcalls-markdown-wins/: expected, input
          toolcalls-openai-choices/: expected, input
          toolcalls-openai-responses/: expected, input
          toolcalls-qwen-malformed-bare/: expected, input
          toolcalls-qwen-malformed-fenced/: expected, input
          toolcalls-qwen-malformed-fenceless/: expected, input
          toolcalls-qwen-truncated/: expected, input
          toolcalls-unrecognized-and-bad-args/: expected, input
          toolcalls-write-delete-cd/: expected, input
          top-execute-with-code-inside/: expected, input
          untagged-execute-fence/: expected, input
          unterminated-fence/: expected, input
          whitespace-input/: expected, input
          write-is-joined-with-text/: expected, input
          xml-delete-and-cd/: expected, input
          xml-execute-fence-outer-fallback/: expected, input
          xml-execute-fenced/: expected, input
          xml-execute-fenceless-multi/: expected, input
          xml-execute-fenceless-single/: expected, input
          xml-execute-lang-bare/: expected, input
          xml-execute-lang-fence-inside/: expected, input
          xml-execute-lang-fence-outside/: expected, input
          xml-execute-lang-timeout/: expected, input
          xml-execute-timeout-5m/: expected, input
          xml-inline-close-and-trailing/: expected, input
          xml-inside-md-fence-ignored/: expected, input
          xml-lang-detect-bash-multi/: expected, input
          xml-lang-detect-bash-single/: expected, input
          xml-lang-detect-py-ailib/: expected, input
          xml-lang-detect-python-cli-as-bash/: expected, input
          xml-lang-detect-shebang-bash/: expected, input
          xml-lang-detect-shebang-py/: expected, input
          xml-mixed-fenced-exec-fenceless-write/: expected, input
          xml-unclosed-interrupted/: expected, input
          xml-unterminated-at-eof/: expected, input
          xml-write-fenced/: expected, input
          xml-write-fenceless/: expected, input
      MdLangMd/: Spec.lean, Utils.lean
    Common/
    GenerateGoogleAiFunctions/: gen-google-ai-functions.ts
    Server/
  core/: array_match.ts, array.ts, assertEqArrays.ts, asserts.ts, char.ts, confirmStable.ts, deepEqual.ts, delay.ts, entries.ts, enum.ts, iterator.ts, lazy.ts, LoadingOrErrorOrSuccess.ts, map-get-set-using-normalizer.ts, map.ts, memoize-async.ts, memoize.ts, nil.ts, non-empty-array.ts, non-empty-map.ts, non-empty-record.ts, non-empty-set.ts, non-empty-string-trimmed.ts, non-empty-string.ts, pluralize.ts, pojo.ts, record.ts, retry.ts, selectOption.ts, sets-get-set-using-normalizer.ts, sets.ts, sort.ts, string.ts, stringToUid.ts, these-named.ts, these.ts, toBoolean.ts, toHex.ts, toValidDate.ts, types.ts, undefined.ts, uuid.ts, withError.ts, zipStrictObjects.ts
    number/: countDigitsBeforeAndAfterDot.ts, nOfDigitsAfterDot.ts, nOfDigitsBeforeDot.ts
    toNumber/: test-data.ts, validInt.test.ts, validInt.ts, validNonNegativeInt.test.ts, validNonNegativeInt.ts, validNonNegativeNumber.test.ts, validNonNegativeNumber.ts, validNumber.test.ts, validNumber.ts, validPercent.test.ts, validPercent.ts
  core-valibot/: non-empty-array-valibot.test.ts, non-empty-array-valibot.ts, non-empty-map-valibot.test.ts, non-empty-map-valibot.ts, non-empty-record-valibot.test.ts, non-empty-record-valibot.ts, non-empty-set-valibot.test.ts, non-empty-set-valibot.ts, non-empty-string-trimmed-valibot.test.ts, non-empty-string-trimmed-valibot.ts, non-empty-string-valibot.test.ts, non-empty-string-valibot.ts
    toNumber/: validInt-valibot.test.ts, validInt-valibot.ts, validNonNegativeInt-valibot.test.ts, validNonNegativeInt-valibot.ts, validNonNegativeNumber-valibot.test.ts, validNonNegativeNumber-valibot.ts, validNumber-valibot.test.ts, validNumber-valibot.ts, validPercent-valibot.test.ts, validPercent-valibot.ts
  extension/: biome.json, bun.lock, flake.nix, manifest.json, package.json, tsconfig.json, vite.aistudio-defaults.config.ts, vite.config.ts
    aistudio-select-system-instruction-on-enter-chrome-extension-src/: chrome-env.d.ts, content.ts, manifest.json, popup.html, popup.ts
    src/: config.ts, content.ts, injected.ts, types.ts, vite-env.d.ts
      providers/: registry.ts, TODO.md, types.ts
        aistudio/: angular.ts, index.ts, jsonExporter.ts, networkParser.ts, promptBox.ts, variantDetector.ts
        chatgpt/: index.ts, networkParser.ts, promptBox.ts
        deepseek/: index.ts, networkParser.ts, promptBox.ts
        kimi/: index.ts_, networkParser.ts_, promptBox.ts_
        qwen/: index.ts, networkParser.ts, promptBox.ts
        shared/: composer.ts, markdown.ts, openaiSseTools.ts, sse.ts
      ui/: autoScroll.ts, statusBadge.ts
      utils/: dom.ts
      ws/: client.ts
    tests/: chatgptParser.test.ts, deepseekParser.test.ts, networkParser.test.ts, qwenParser.test.ts, variantDetector.test.ts
  frontend/: bun.lock, package.json, README.md, tsconfig.json, vite.config.ts
    server/
    src/: app.d.ts, app.html, cli.ts
      lib/: index.ts
        assets/: favicon.svg
        components/: CodeBlockCard.svelte, ExtractModal.svelte, LogsDrawer.svelte, PreferenceVoteCard.svelte, PromptComposer.svelte, ProseMarkdown.svelte, PwdBar.svelte, SettingsModal.svelte, TopBar.svelte, TurnCard.svelte
        server/: env.ts, formatter.ts, fsOps.ts, httpStatic.ts, logger.ts, oomGuard.ts, orchestrator.ts, orchestratorDispatch.ts, orchestratorQueue.ts, orchestratorQueueState.ts, orchestratorTransport.ts, orchestratorVotes.ts, promptQueue.ts, runner.ts, settings.ts, state.ts, types.ts, wsHandlers.ts
        ui/: bridge.svelte.ts, markdown.ts, uiConfig.svelte.ts
      routes/: +layout.svelte, +page.svelte, layout.css
    static/: robots.txt
    tests/: ai-execute-cli.test.ts, commandParser.test.ts, fsOps.test.ts, golden.test.ts, logger.test.ts, mdExtractor.test.ts, promptQueue.test.ts, runner.test.ts, settings.test.ts, state.test.ts, toolCalls.test.ts
  shared-old/: commandParser.ts, langDetect.ts, mdExtractor.ts, responseBlocks.ts, toolCallMapper.ts, toolCalls.ts, toolCallSchemas.ts, types.ts, xmlProtocol.ts
    toolCalls/: instructions.ts, jsonProviders.ts, jsonScan.ts, markup.ts, types.ts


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
