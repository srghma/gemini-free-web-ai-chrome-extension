You are in /home/srghma/projects/gemini-free-web-ai

 gemini-free-web-ai  lez . --only-files --recurse --color=never --icons=never --json --git-ignore --include-glob '*.lean' --include-glob '*.ts' -I 'golden' | lez-compact
./: Main.lean
  backend/: AiResponseParser.lean, AiResponseParserSpec.lean, ApiTypes.lean, Codec.lean, Common.lean, JsonCodec.lean, JsonCodecExtra.lean, LenientJsonParser.lean, NonEmptyExtra.lean, RawExecute.lean, Server.lean, ServerSpec.lean, TsJsonCodecExtra.lean
    AiResponseParser/: AilibCommand.lean, CommandParser.lean, JsonToolProviders.lean, LangDetect.lean, Lexer.lean, MdExtractor.lean, MultilineCodeBlocks.lean, ParseItExtra.lean, StringUtils.lean, ToolCallMapper.lean, Types.lean, ValidFilePath.lean, ValidMinutesDuration.lean
      AilibCommand/: JsonCodec.lean
      KnownCodeLanguages/: FromFence.lean, JsonCodec.lean, LexSpec.lean, ToFence.lean, Types.lean
      Lexer/: Attrs.lean, Directives.lean, Fences.lean, ToolCalls.lean, Types.lean, XmlBlocks.lean
      MdExtractor/: Extract.lean, MatchDirectives.lean, PathHeuristics.lean
      StringUtils/: Case.lean, CharIs.lean, Search.lean, TrimSplit.lean
      Types/: FromString.lean, JsonCodec.lean, ToFromStringCommon.lean, ToString.lean, ToStringDoc.lean
      ValidFilePath/: JsonCodec.lean
      ValidMinutesDuration/: JsonCodec.lean
    AiResponseParserSpec/: Main.lean
      Golden/: Spec.lean, Utils.lean
      MdLangMd/: Spec.lean, Utils.lean
    ApiTypes/
      Common/
        PreferenceVote/: Types.lean
        Turn/: Types.lean
      Extension/
        Envelope/: In.lean
        ExportChatJson/: In.lean
        SelectVariant/: Out.lean
        StatusRunning/: Out.lean
        SubmitPrompt/: Out.lean
        TabChatUpdate/: In.lean
        TabConnected/: In.lean
        TabDisconnected/: In.lean
        TriggerExport/: Out.lean
      Frontend/
        ApplyExtract/: In.lean, Out.lean
        CancelTask/: In.lean, Out.lean
        ClearPromptQueue/: In.lean, Out.lean
        EditTurn/: In.lean, Out.lean
        EnqueuePrompt/: In.lean, Out.lean
        ExecuteBlock/: In.lean, Out.lean
        ExportTab/: In.lean, Out.lean
        GetState/: In.lean, Out.lean
        ListDirs/: In.lean, Out.lean
        MoveQueuedPrompt/: In.lean, Out.lean
        PlanExtract/: In.lean, Out.lean
        RemoveQueuedPrompt/: In.lean, Out.lean
        RunTurnCommands/: In.lean, Out.lean
        SelectVariant/: In.lean, Out.lean
        SendQueuedPromptNow/: In.lean, Out.lean
        SetAutoExecute/: In.lean, Out.lean
        SetCwd/: In.lean, Out.lean
        SetServerConfig/: In.lean, Out.lean
        SubmitPrompt/: In.lean, Out.lean
        UpdateQueuedPrompt/: In.lean, Out.lean
        WriteBlock/: In.lean, Out.lean
    Common/: CommandExec.lean, Exec.lean, Formatter.lean
    GenerateTs/: Main.lean
    JsonCodec/: Basic.lean, Common.lean, Compat.lean, Constructors.lean, Error.lean, Migration.lean, Sum.lean
    JsonCodecExtra/: PathCodec.lean
    LenientJsonParser/: Core.lean, Spans.lean, Tests.lean
    NonEmptyExtra/: JsonCodec.lean
    RawExecute/: Main.lean
    Server/: Config.lean, Http.lean, Main.lean, PidLock.lean, Queue.lean, Runner.lean, State.lean, Task.lean, Worker.lean
    ServerSpec/: Spec.lean
      Runner/: Spec.lean, Utils.lean
    TsJsonCodecExtra/: Codec.lean, Constructors.lean, Schema.lean
  core/: array_match.ts, array.ts, assertEqArrays.ts, asserts.ts, char.ts, confirmStable.ts, deepEqual.ts, delay.ts, entries.ts, enum.ts, iterator.ts, lazy.ts, LoadingOrErrorOrSuccess.ts, map-get-set-using-normalizer.ts, map.ts, memoize-async.ts, memoize.ts, nil.ts, non-empty-array.ts, non-empty-map.ts, non-empty-record.ts, non-empty-set.ts, non-empty-string-trimmed.ts, non-empty-string.ts, pluralize.ts, pojo.ts, record.ts, retry.ts, selectOption.ts, sets-get-set-using-normalizer.ts, sets.ts, sort.ts, string.ts, stringToUid.ts, these-named.ts, these.ts, toBoolean.ts, toHex.ts, toValidDate.ts, types.ts, undefined.ts, uuid.ts, withError.ts, zipStrictObjects.ts
    number/: countDigitsBeforeAndAfterDot.ts, nOfDigitsAfterDot.ts, nOfDigitsBeforeDot.ts
    toNumber/: test-data.ts, validInt.test.ts, validInt.ts, validNonNegativeInt.test.ts, validNonNegativeInt.ts, validNonNegativeNumber.test.ts, validNonNegativeNumber.ts, validNumber.test.ts, validNumber.ts, validPercent.test.ts, validPercent.ts
  core-valibot/: non-empty-array-valibot.test.ts, non-empty-array-valibot.ts, non-empty-map-valibot.test.ts, non-empty-map-valibot.ts, non-empty-record-valibot.test.ts, non-empty-record-valibot.ts, non-empty-set-valibot.test.ts, non-empty-set-valibot.ts, non-empty-string-trimmed-valibot.test.ts, non-empty-string-trimmed-valibot.ts, non-empty-string-valibot.test.ts, non-empty-string-valibot.ts
    toNumber/: validInt-valibot.test.ts, validInt-valibot.ts, validNonNegativeInt-valibot.test.ts, validNonNegativeInt-valibot.ts, validNonNegativeNumber-valibot.test.ts, validNonNegativeNumber-valibot.ts, validNumber-valibot.test.ts, validNumber-valibot.ts, validPercent-valibot.test.ts, validPercent-valibot.ts
  extension/: vite.aistudio-defaults.config.ts, vite.config.ts
    aistudio-select-system-instruction-on-enter-chrome-extension-src/: chrome-env.d.ts, content.ts, popup.ts
    src/: config.ts, content.ts, injected.ts, types.ts, vite-env.d.ts
      providers/: registry.ts, types.ts
        aistudio/: angular.ts, index.ts, jsonExporter.ts, networkParser.ts, promptBox.ts, variantDetector.ts
        chatgpt/: index.ts, networkParser.ts, promptBox.ts
        deepseek/: index.ts, networkParser.ts, promptBox.ts
        kimi/
        qwen/: index.ts, networkParser.ts, promptBox.ts
        shared/: composer.ts, markdown.ts, openaiSseTools.ts, sse.ts
      ui/: autoScroll.ts, statusBadge.ts
      utils/: dom.ts
      ws/: client.ts
    tests/: chatgptParser.test.ts, deepseekParser.test.ts, networkParser.test.ts, qwenParser.test.ts, variantDetector.test.ts
  frontend/: vite.config.ts
    server/
    src/: app.d.ts, cli.ts
      lib/: index.ts
        assets/
        components/
        server/: env.ts, formatter.ts, fsOps.ts, httpStatic.ts, logger.ts, oomGuard.ts, orchestrator.ts, orchestratorDispatch.ts, orchestratorQueue.ts, orchestratorQueueState.ts, orchestratorTransport.ts, orchestratorVotes.ts, promptQueue.ts, runner.ts, settings.ts, state.ts, types.ts, wsHandlers.ts
        ui/: bridge.svelte.ts, markdown.ts, uiConfig.svelte.ts
      routes/
    static/
    tests/: fsOps.test.ts, logger.test.ts, promptQueue.test.ts, runner.test.ts, settings.test.ts, state.test.ts
  shared/: commandParser.ts, langDetect.ts, mdExtractor.ts, responseBlocks.ts, toolCallMapper.ts, toolCalls.ts, toolCallSchemas.ts, types.ts, xmlProtocol.ts
    toolCalls/: instructions.ts, jsonProviders.ts, jsonScan.ts, markup.ts, types.ts

use this protocol to interact with project

for small edits and analysis You give me code of x.py file that I will put into /home/srghma/projects/gemini-free-web-ai dir and execute and return You the output. This script may import `ailib`

to write some file - write `WRITE relpath\n```...content````, but no need to write `WRITE x.py\n```python\n...code\n```` - instead write `EXECUTE\n```python\n...code\n````

- Always use `r = ailib.Report()`, `with r.step("...") as s: s.add(...)`, gate dependent steps with `if r.all_ok:`, and end with `r.finish(); sys.exit(0 if r.all_ok else 1)`.
- Make scripts idempotent (re-runs happen). Never guess line numbers or blindly overwrite existing files; inspect first, edit bottom-to-top, use `expect_start`/`expect_end` or anchors.
- Use `rtk` where helpful to save tokens.

## `ailib` API

- Logging: `log_section(t)`, `log_ok(m)`, `log_warn(m)`, `log_err(m)`
- Files (1-indexed):
  - `show_lines(path, from_line, to_line, numbered=False)`
  - `show_match(path, pattern, before=2, after=10, regex=False, numbered=False)`
  - `find_lines(path, pattern, regex=False) -> list[int]`, `find_line(path, pattern, regex=False, unique=True) -> int`
  - `replace_lines(path, from_line, to_line, new_text, expect_start=None, expect_end=None)`
  - `remove_lines(path, from_line, to_line, expect_start=None, expect_end=None)`
  - `rm(path)`
  - `replace_between(path, start_anchor, end_anchor, new_text, inclusive=True)`
  - `replace_text(path, old, new, count=1)` (will throw `old text is too large (>5 lines or >200 chars)` if text is too big, prefer using replacement by lines)
  - `ensure_text(path, old, new, count=1)`
  - `replace_regex(path, pattern, repl, count=1)`, `insert_before(path, anchor, text)`, `insert_after(path, anchor, text)`
  - `write_new_file(path, content, skip_if_exists=False)`
- Commands (strip ANSI, `tail=0` for full output):
  - `run(cmd, timeout=300, tail=30, env=None, check=False, strip_ansi=True, quiet=False) -> (rc, out)`
  - `git(*args, tail=30, check=False, rtk=None, quiet=False)` (`rtk=None` auto-uses `rtk` for status/log/diff/commit/push/pull/fetch)
  - `git_branch()`, `git_rev(ref="HEAD")`, `git_is_clean()`, `git_is_ancestor(ancestor, descendant)`, `temp_checkout(ref)` (ctx mgr)
  - `rg(*args, tail=30, check=False)`, `fd(*args, tail=30, check=False)`
  - `gh(*args, tail=30, check=False, rtk=None, json_out=False)` (`json_out=True` parses JSON)
  - `cargo_test(packages, extra=None)`, `cargo_build(release=True, packages=(), extra=None)`, `cargo_check(packages, extra=None)`, `cargo_clippy(packages, extra=None)` (`-j 3` via `rtk`)
  - `rustfmt_check(*paths)`, `patchelf_gui(binary="target/release/wezterm-gui")`
- Lean 4 (`lean-beam` + `lean-lsp-mcp`):
  - `lean_beam_ensure(root=".", timeout=15.0)` (detached `lean-beam serve`; never run `lean-beam serve &` via `run`), `lean_beam_stop(root=".")` (stop before `lake build -j 3`)
  - `lean_beam(*args, root=".", tail=40, check=False) -> (rc, out)` (e.g. `"sync", "Path/To/File.lean"`, `"run-at", ...`, `"goals", "before", ...`, `"todo", ...`, `"save", ...`, `"refresh", ...`)
  - `lean_lsp(tool=None, arguments=None, root=".", timeout=60.0) -> (rc, out)` (`tool=None` lists tools; e.g. `"lean_loogle"`, `"lean_leansearch"`, `"lean_local_search"`, `"lean_hammer_premise"`, `"lean_verify"`, `"lean_term_goal"`)
- Groq (`groq-sdk`-compatible HTTP; OpenAI-style streaming, reasoning-safe):
  - `groq_chat(messages, model="openai/gpt-oss-120b", *, temperature=0.6, max_tokens=4096, top_p=0.95, reasoning_effort=None, timeout=300, quiet=False) -> str` (streams SSE, appends `choices[0].delta.content`, **ignores `delta.reasoning`**, strips inline `<think>...</think>`)
  - `groq_agent(task, *, model="openai/gpt-oss-120b", cwd=None, max_steps=20, command_timeout=300, system=None, quiet=False) -> str` (hands a long task to a Groq subagent: it runs `EXECUTE` fenced blocks in `cwd`, sees output, loops until it replies without any `EXECUTE` — returns that final message)
  - `GROQ_DEFAULT_MODEL = "openai/gpt-oss-120b"`
- `ailib` is a package: `~/.dotfiles/python/ailib/{__init__.py,lib/}`; implementation in `lib/` (`_core`, `files`, `run`, `cargo`, `git`, `tools`, `lean`, `report`, `groq`), `__init__` re-exports all names (private helpers stay reachable via `ailib.groq.*`).

dont respond with ```tool_calls anymore!, dont call it! forget about ```tool_calls

respond ONLY with
EXECUTE EXECUTE\n```python\n...code\n```
or
EXECUTE EXECUTE\n```bash\n...code\n```
or
with WRITE WRITE absorrelpath\n```\n...code\n```

fix

respond ONLY with <EXECUTE>\nEXECUTE\n```python\n...code\n```</EXECUTE>
or <EXECUTE>\nEXECUTE\n```bash\n...code\n```</EXECUTE>
or with <WRITE absorrelpath>\nEXECUTE\n```\n...code\n```</WRITE>
