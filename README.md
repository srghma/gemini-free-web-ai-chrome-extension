# gemini-free-web-ai

A Chrome extension plus a local Lean server that let you drive *free web* AI
chats — Google AI Studio, ChatGPT, DeepSeek, Qwen, … — from one dashboard. The
extension taps the network traffic of each supported chat page (WebSocket
`/ws`) and mirrors the conversation into the server; the server serves a static
SvelteKit UI (`/ui`) that lets you talk to every connected tab from one place.

```
extension  <-WebSocket /ws->  **Lean server**  <-WebSocket /ui->  static SvelteKit UI (HTML+JS+CSS, served by the same Lean server)
```

Because the server sees the assistant's replies in full, it can turn a consumer
web chat into a coding agent: the model emits `EXECUTE` / `WRITE` / `CD` /
`DELETE` blocks, the daemon runs them in a chosen working directory, and feeds
the output back into the chat — optionally in a loop (auto-execute), so code is
actually executed on your machine with no API keys and no DOM scraping.

> `system-instruction.md` is the harness prompt for the *user's* assistant
> session. It is **not** read by the server or the extension.

See **[PLAN.md](./PLAN.md)** for design principles, roadmap and known issues.

---

## How it works

```
Chrome tab (MAIN world)            Chrome tab (ISOLATED world)
  extension/src/injected.ts          extension/src/content.ts
   • hooks XMLHttpRequest + fetch     • WebSocket client
   • detects provider by URL          • provider registry dispatch
   • dispatches bridge_generation_*   • DOM hydration (cold-load history only)
        │                                    │
        └────────────── WebSocket ───────────┘
                            │ /ws
                 Lean server (`lake exe server`, default :5173)
                 • Server/WsRouter.lean: extension + UI event handlers
                 • Server/Worker.lean + Queue.lean: queue, batch, auto-exec
                 • Server/Runner.lean: subprocess execution (python/bash/node/bun)
                 • Common/Formatter.lean: PREVIOUS_*_OUTPUT formatting
                 • Server/FsOps.lean: WRITE / DELETE / CD filesystem ops
                 • Server/Http.lean: serves frontend/build (HTML + JS + CSS)
                 • Server/Settings.lean + State.lean: tabs, persisted settings
                            │ /ui
                 static SvelteKit UI (bridge.svelte.ts ⇄ /ui)
```

Two WS channels, both served by the Lean binary: **extension** (`/ws`, one per Chrome tab) and **UI** (`/ui`, the dashboard). Replies are captured by intercepting the page's own network
stream — no API keys, no scraping the DOM for live text.

### Providers

| Provider | Host | Transport | Parser |
|---|---|---|---|
| AI Studio | `aistudio.google.com` | XHR (Closure RPC) | `providers/aistudio/networkParser.ts` |
| ChatGPT | `chatgpt.com` | fetch SSE, delta-v1 patches | `providers/chatgpt/networkParser.ts` |
| DeepSeek | `chat.deepseek.com` | fetch SSE, relative `-1` fragments | `providers/deepseek/networkParser.ts` |
| Qwen | `chat.qwen.ai` | fetch SSE, OpenAI-style + `phase` | `providers/qwen/networkParser.ts` |
| ~~Kimi~~ | ~~`www.kimi.com`~~ | **removed** (files kept as `*.ts_`; real transport was Connect-RPC over fetch) | — |

Parsers are pure `(raw: string) => string`, unit-tested from **real captured
frames**. `providers/shared/{composer,markdown}.ts` hold shared button-detection
and DOM→Markdown logic.

### The command protocol the model emits
- **Tool calls**: when `tools` are supplied, the model may also reply with a fenced ```tool_calls JSON block (emulated tool calling, like `opencode-deepseek`). Parsed by the Lean `AiResponseParser.Lexer.ToolCalls` / `JsonToolProviders` modules; the extension side of the schema lives in `extension/src/shared/toolCallSchemas.ts`.


````text
EXECUTE
```python
print("hi")
```

WRITE src/foo.ts
```ts
export const x = 1
```

CD ~/projects/thing
DELETE old.txt
````

- `EXECUTE(timeout=10m)` overrides the default 1h timeout.
- Fence language selects the runtime: `python`, `bash`, `node`, `bun`.
- Untagged `EXECUTE` fences default to Python (per-provider toggle in Settings).
- `IGNORE_PREV` cancels the preceding command/write.
- Parsing lives in the Lean `AiResponseParser` library (`backend/AiResponseParser/`). Both the running server and the standalone `raw-execute` binary use it; the old TypeScript `shared/commandParser.ts` is gone.

---

## Repository layout

```text
core/                     # vendored ADT library (Option/Sum/Except) — wired via @core/*
core-valibot/             # same ADTs, valibot-typed

extension/                # Chrome MV3 (built with @crxjs/vite-plugin)
  manifest.json           # host matches + content scripts
  src/
    injected.ts           # MAIN world: XHR + fetch interception, bridge_generation_* events
    content.ts            # ISOLATED world: WS client, provider dispatch, DOM hydration
    providers/            # aistudio, chatgpt, deepseek, qwen, shared, registry.ts  (kimi/ kept as *.ts_)
    config.ts             # wsUrl = ws://localhost:5173/ws
  tests/                  # parser unit tests (real captured frames)

  # Second, independent extension bundled by the same `just ext-build`:
  # "AI Studio Defaults" — auto-selects the system instruction, default thinking
  # level, and Function Calling declarations on new aistudio.google.com chats.
  aistudio-select-system-instruction-on-enter-chrome-extension-src/
    manifest.json         # MV3, matches aistudio.google.com, storage permission
    content.ts            # auto-fills AI Studio composer / function-declarations dialog
    popup.ts popup.html   # settings: sys-instruction index, thinking level, enable Function Calling
    chrome-env.d.ts
  vite.aistudio-defaults.config.ts  # separate Vite build → aistudio-select-system-instruction-on-enter-chrome-extension-dist/

frontend/                 # static SvelteKit app — HTML + JS + CSS only, no server code
  src/
    lib/ui/               # bridge.svelte.ts (WS client to /ui), uiConfig
    lib/components/       # TopBar, PwdBar, TurnCard, CodeBlockCard, PromptComposer, …
    routes/+page.svelte   # dashboard
  build/                  # output of `bun run build` (adapter-static), served by the Lean server

backend/                  # Lean 4 — the whole runtime: server, parser, codec, tests
  AiResponseParser/       # command protocol (EXECUTE/WRITE/CD/DELETE), tool calls, markdown extraction
  AiResponseParserSpec/   # golden parser specs (run with `lake exe ai-response-parser-spec`)
  ApiTypes/               # all WS message types (Extension/* and Frontend/*)
  GenerateTs/             # `lake exe generate-ts ../shared` — emits TS types from the Lean codecs
  GenerateGoogleAiFunctions/  # `lake exe generate-google-ai-functions ../google-ai-functions.json`
  JsonCodec/              # derive-style JSON codec for Lean types
  TsJsonCodecExtra/       # TS-side helpers emitted alongside the generated types
  Common/                 # Exec.lean (subprocess), Formatter.lean (PREVIOUS_*_OUTPUT), CommandExec.lean
  Server/
    Main.lean             # `lake exe server` entry (lean-tea HTTP + WS on :5173)
    Config.lean           # CLI + resolved ServerConfig
    Http.lean             # serves frontend/build with index.html fallback
    WsRouter.lean         # /ws (extension) + /ui (frontend) routing
    State.lean Worker.lean Queue.lean PromptQueue.lean  # tab sessions, queue, auto-exec loop
    Runner.lean Task.lean # subprocess execution (python/bash/node/bun) + timeouts
    FsOps.lean            # WRITE / DELETE / CD
    Settings.lean         # persisted settings (XDG config)
    Logger.lean           # exec log, raw WS log, cmd_*.log under /tmp/gemini_bridge_logs
    PidLock.lean RateLimiter.lean TabDispatch.lean TurnParser.lean
  ServerSpec/             # server integration specs (`lake exe server-spec`)
  RawExecute/             # `lake exe raw-execute` — offline apply of an AI reply (no daemon)

shared/                   # GENERATED by `lake exe generate-ts` from backend/ApiTypes — DO NOT EDIT
  common/ extension/ frontend/   # typed WS envelopes used by extension and frontend

---

## Requirements

- **NixOS**, Lean 4 (`leanprover/lean4:v4.37.1`, see `backend/lean-toolchain`), Bun ≥ 1.4, Python 3.14, Nushell.
- Lean deps (`spec`, `nonempty`, `lean-tea`) resolved from local paths — see `backend/lakefile.toml`.
- `ailib` package at `~/.dotfiles/python/ailib/` (used by subprocess scripts;
  includes the server-side `groq_chat` / `groq_agent`).
- The *AI's* session (see `system-instruction.md`) also expects `rg`, `fd`,
  `sd`, `gh`, `rtk`, `copyq`, `wezterm`.
- Bound-build convention on this machine: `LEAN_NUM_THREADS=3`, `cargo -j 3`,
  `lake build -j 3`.

### Optional: Groq (server-side, no browser)

`ailib.groq_*` (Python, invoked from the daemon's subprocess runner) talks to Groq directly (OpenAI-compatible SSE):

- Key resolution: `$GROQ_API_KEY`, else `~/.dotfiles/secrets/groq-key.env`
  (`GROQ_API_KEY=…`, or a bare `gsk_…` line).
- `groq_chat(messages, model="openai/gpt-oss-120b")` → answer text
  (ignores `delta.reasoning`, strips inline `<think>`).
- `groq_agent(task, cwd=…)` → runs `EXECUTE` blocks in a loop until done.

```py
import ailib
print(ailib.groq_chat([{"role": "user", "content": "hi"}]))
ailib.groq_agent("count TODOs in src/", cwd="~/projects/gemini-free-web-ai")
```

---

## Running

```bash
just setup          # install deps (extension + frontend)
just build          # generate TS types + google-ai-functions.json, build extension + frontend
just serve          # build + run the Lean server (`lake exe server`) on :5173
just all            # lint + test + build (extension, frontend, backend) — must be green
just fmt            # format extension + frontend
just test           # extension tests + Lean parser/server specs
```

- **UI**: <http://localhost:5173> (static files from `frontend/build`, served by the Lean server)
- **Extension WS**: `ws://localhost:5173/ws`
- **UI WS**: `ws://localhost:5173/ui`
- **Port**: `--port` CLI flag on `lake exe server` (default 5173)
- **Static dir**: `--static-dir` (default `../frontend/build`)
- **State dir**: `--state-dir` (default `~/.local/state/gemini-bridge`)
- **Settings file**: `$XDG_CONFIG_HOME/gemini-bridge/settings.json`
  (override with `GEMINI_BRIDGE_SETTINGS_PATH`; tests set their own).

### Loading the extension

`just ext-build` (part of `just all`) builds **two** Chrome extensions:

1. `extension/dist` — the bridge (Watches chat pages, connects to the Lean server).
2. `extension/aistudio-select-system-instruction-on-enter-chrome-extension-dist` — "AI Studio Defaults" (auto-selects system instruction / thinking level / Function Calling declarations on new AI Studio chats). This one is independent of the daemon and can be loaded on its own.

Load whichever you need:

1. Chrome → `chrome://extensions` → Developer mode → **Load unpacked** →
   select `extension/dist` (and/or the AI Studio Defaults folder).
2. Open a supported chat site; the status badge shows the daemon connection.
3. **After every rebuild: reload the extension, then refresh the page.**

---

## Apply an AI reply offline (`raw-execute`)

`lake exe raw-execute` runs the *same* protocol parser and execution primitives the
server uses, but standalone — no daemon, no browser tab:

```bash
cd backend
lake exe raw-execute reply.md                  # apply WRITE/EXECUTE/CD/DELETE blocks
lake exe raw-execute reply.md --dir ~/scratch  # in a chosen working directory
cat reply.md | lake exe raw-execute --stdin    # from stdin
lake exe raw-execute reply.md --dry-run        # plan only
lake exe raw-execute reply.md --stop-on-error  # stop on first failure
```

It understands the native markdown protocol, the ```tool_calls JSON blocks,
and the `<EXECUTE>`/`<WRITE>`/`<DELETE>`/`<CD>` XML-tag protocol. Exit code
is 0 if everything succeeded, 1 on command failure, 2 on usage/parse error.

## Daily workflow

1. Open a supported chat in Chrome and start `just serve`.
2. The dashboard lists connected tabs. Pick one; set its **pwd** (the working
   directory commands run in) via the `pwd` bar — a green check confirms it.
3. Chat normally. When the model emits `EXECUTE`, use **Run** on the code block,
   or enable **auto-execute** to let it run and feed output back automatically.
4. Results (`PREVIOUS_*_OUTPUT`) are sent back as the next prompt; in
   auto-execute mode the loop continues until the model stops emitting commands.

---

## Debugging

- **Extension**: `window.__bridgeDebug` in the page console (provider,
  transport, last URL, last request payload, response length/tail).
- **Network taps** (paste in the site's console before sending): the `__net`,
  `__cap`, `__cgpt` snippets used during development tee fetch/XHR/WS, decode
  frames, and print what the parser would extract.
- **Raw WS log**: `$STATE_DIR/bridge_websocket_raw.log` (rotated by `Server/Logger.lean`;
  override with `GEMINI_BRIDGE_RAW_LOG_FILE`).
- **Execution log**: `$STATE_DIR/bridge_execution.log`
  (override with `GEMINI_BRIDGE_LOG_FILE`).
- **Command output logs**: `/tmp/gemini_bridge_logs/cmd_*.log` (auto-pruned).
- **Daemon log**: stdout of `just serve` (or `lake exe server --port … --static-dir …`).

---

## Design rules (see PLAN.md for the full rationale)

1. **No exceptions for control flow.** In Lean the parser/runner code returns
   `Except`/`Option`/`Sum` with tagged error types; on the TS side
   (`extension/`, `frontend/`) the same ADTs live in `core/types.ts`, wired via
   the `@core/*` alias. Domain errors are tagged unions (`{ type: "…" }`) with
   `assertNever` for exhaustiveness. `throw` is only for programmer error /
   process edges. The wire types crossing the WS boundary are generated from
   `backend/ApiTypes` into `shared/` by `lake exe generate-ts`.
2. **Real data before parser code.** Capture a live frame, make it a test
   fixture, then write the parser. Every provider bug so far came from coding
   against an assumed format.
3. **Idempotent, inspect-before-write edits.**
