# gemini-free-web-ai

 I have extension that watches what ai responds eg. in aistudio.google.com and in chatgpt.com , kind of multiplexer, user will be able to talk with both pages through web app, extension <-websocket-> lean server <-rest-> sveltekit app

Drive any *free web* AI chat (Google AI Studio, ChatGPT, DeepSeek, Qwen, …) from
a local execution daemon, so the model can actually **run code on your machine**:
it emits `EXECUTE` / `WRITE` / `CD` / `DELETE` blocks, the daemon runs them in a
chosen working directory, and feeds the output back into the chat — optionally
in a loop (auto-execute), turning a consumer web chat into a coding agent.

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
                            │
                 server (Bun, default :5173)
                 • wsHandlers: tab_connected / tab_chat_update / ui_*
                 • orchestrator: enqueueBatch → runner → formatter
                 • executes commands in the tab's cwd
                 • sends results back into the page's prompt box
                 • SvelteKit UI  (bridge.svelte.ts ⇄ /ui)
```

Two WS channels: **extension** (`/ws`, one per Chrome tab) and **UI** (`/ui`,
the dashboard). Replies are captured by intercepting the page's own network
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
- **Tool calls**: when `tools` are supplied, the model may also reply with a fenced ```tool_calls JSON block (emulated tool calling, like `opencode-deepseek`). Parsed by `shared/toolCalls.ts`; prompt injection via `buildToolInstructions()`.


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
- Parsing lives in `shared/commandParser.ts` (used by both server and UI).

---

## Repository layout

```text
core/                     # vendored ADT library (Option/Sum/Except) — wired via @core/*
shared/                   # used by BOTH server and extension
  types.ts                # ExtractedTurn, TabSessionDto, UiStateSnapshot, CodeBlockResultDto
  commandParser.ts        # EXECUTE/WRITE/CD/DELETE parser → Except<CommandParseError, …>
  mdExtractor.ts          # file-path detection / extraction from markdown

extension/                # Chrome MV3 (built with @crxjs/vite-plugin)
  manifest.json           # host matches + content scripts
  src/
    injected.ts           # MAIN world: XHR + fetch interception, bridge_generation_* events
    content.ts            # ISOLATED world: WS client, provider dispatch, DOM hydration
    providers/            # aistudio, chatgpt, deepseek, qwen, shared, registry.ts  (kimi/ kept as *.ts_)
    config.ts             # wsUrl = ws://localhost:5173/ws
  tests/                  # parser unit tests (real captured frames)

server/                   # SvelteKit + Bun WS/HTTP daemon
  src/cli.ts              # production entry (Bun.serve, serves UI + WS on :5173)
  src/lib/server/
    orchestrator.ts       # queue, batch execution, submit results back, auto-exec
    wsHandlers.ts         # extension + UI event handlers
    runner.ts             # subprocess execution (python/bash/node/bun)
    formatter.ts          # PREVIOUS_*_OUTPUT formatting for the reply
    fsOps.ts              # WRITE/DELETE/CD filesystem ops
    state.ts settings.ts  # tab sessions, persisted settings
    logger.ts             # logs + raw WS log + cmd output logs
    env.ts httpStatic.ts oomGuard.ts
  src/lib/ui/             # bridge.svelte.ts (WS client), uiConfig, markdown
  src/lib/components/     # TopBar, PwdBar, TurnCard, CodeBlockCard, PromptComposer, …
  src/routes/+page.svelte # dashboard
  tests/                  # commandParser, fsOps, runner, mdExtractor, settings
```

---

## Requirements

- **NixOS**, Bun ≥ 1.4, Python 3.14, Nushell.
- `ailib` package at `~/.dotfiles/python/ailib/` (used by subprocess scripts;
  includes the server-side `groq_chat` / `groq_agent`).
- The *AI's* session (see `system-instruction.md`) also expects `rg`, `fd`,
  `sd`, `gh`, `rtk`, `copyq`, `wezterm`.
- Bound-build convention on this machine: `LEAN_NUM_THREADS=3`, `cargo -j 3`,
  `lake build -j 3`.

### Optional: Groq (server-side, no browser)

`ailib.groq_*` talks to Groq directly (OpenAI-compatible SSE):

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
just setup          # install deps (extension + server)
just dev            # dev: Vite :5173 proxying internal backend :18765
just start          # prod: Bun serves UI + WS on :5173
just all            # lint + test + build (extension + server) — must be green
just fmt            # format both
```

- **UI**: <http://localhost:5173>
- **Extension WS**: `ws://localhost:5173/ws` (production; dev proxies it)
- **Port**: `GEMINI_BRIDGE_PORT` (default 5173)
- **Settings file**: `$XDG_CONFIG_HOME/gemini-bridge/settings.json`
  (override with `GEMINI_BRIDGE_SETTINGS_PATH`; tests set their own).

### Loading the extension

1. `just ext-build` (or `just all`).
2. Chrome → `chrome://extensions` → Developer mode → **Load unpacked** →
   select `extension/dist`.
3. Open a supported chat site; the status badge shows the daemon connection.
4. **After every rebuild: reload the extension, then refresh the page.**

---

## Apply an AI reply offline (`ai-execute`)

`ai-execute` runs the *same* protocol parser and execution primitives the
server uses, but standalone — no daemon, no browser tab:

```bash
./ai-execute reply.md                       # apply WRITE/EXECUTE/CD/DELETE blocks
./ai-execute reply.md --dir ~/scratch       # in a chosen working directory
cat reply.md | ./ai-execute                 # from stdin
./ai-execute reply.md --dry-run             # plan only
./ai-execute reply.md --stop-on-error       # stop on first failure
```

It understands the native markdown protocol, the ```tool_calls JSON blocks,
and the `<EXECUTE>`/`<WRITE>`/`<DELETE>`/`<CD>` XML-tag protocol. Exit code
is 0 if everything succeeded, 1 on command failure, 2 on usage/parse error.

## Daily workflow

1. Open a supported chat in Chrome and start `just dev`.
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
  `__cap`, `__cgpt`, `__kimi_tap` snippets used during development tee
  fetch/XHR/WS, decode frames, and print what the parser would extract.
- **Raw WS log**: `bridge_websocket_raw.log` (⚠️ unrotated, can reach GBs).
- **Command output logs**: `/tmp/gemini_bridge_logs/cmd_*.log` (auto-pruned).
- **Daemon log**: stdout of `just dev` / `just start`.

---

## Design rules (see PLAN.md for the full rationale)

1. **No exceptions for control flow.** Failure-returning functions yield
   `Except<E, T>` / `Option<A>` / `Sum<L, R>` from `core/types.ts`, with domain
   errors as tagged unions (`{ type: "…" }`) and `assertNever` for
   exhaustiveness. `throw` is only for programmer error / process edges.
   `core/` is wired in via the `@core/*` alias; parsers return `Except`.
2. **Real data before parser code.** Capture a live frame, make it a test
   fixture, then write the parser. Every provider bug so far came from coding
   against an assumed format.
3. **Idempotent, inspect-before-write edits.**
