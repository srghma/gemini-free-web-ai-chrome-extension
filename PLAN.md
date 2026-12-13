# PLAN

Living roadmap + design principles. Update this when direction changes.

---

## Design principles (apply to all future code)

### 1. No exceptions for control flow — use the ADTs in `core/types.ts`

`core/` is a vendored, framework-free ADT library (Lean/Haskell-flavoured).
It is wired in via the `@core/*` tsconfig `paths` alias + Vite `resolve.alias`
in both `extension/` and `server/`; `shared/commandParser.ts` uses a relative
`../core/types` import (Bun's `bun test` from `server/` cannot resolve `@core/*`
for files under `../shared/`). All parsers return tagged-union `Except`s. The rule:

> Functions that can fail return `Except<Error, T>` (or `Option<T>` /
> `Sum<L, R>`). Do **not** `throw` to signal an expected failure, and do not
> use `try/catch` as a branch. `throw` is reserved for *programmer error*
> (assertions, `assertNever`) and truly unrecoverable conditions at the edge
> (e.g. a top-level `main`).

Available in `core/types.ts`:

| Type | Constructors | Meaning |
|---|---|---|
| `Option<A>` | `Option_none`, `Option_some(v)` | optional value |
| `Sum<L, R>` | `Sum_l(l)`, `Sum_r(r)` | two-case sum |
| `Except<E, A>` | `Except_ok(v)`, `Except_error(e)` | ok / error |

Helpers: `Option_map/bind/getD`, `Except_map/mapError/bind/bimap/getD`,
`Except_foldrM`, `Except_partition`, `Except_appTraverse(Fast)`,
`Except_makeArrayParser`, `Except_isOk/isError`, `Sum_mapl/mapr/partition`.

For domain errors, prefer a **tagged union**, not `Error` subclasses:

```ts
type ParseError =
  | { type: "not-sse"; firstLine: string }
  | { type: "bad-json"; line: number; raw: string }
  | { type: "empty" };

function parseSse(raw: string): Except<ParseError, string> { ... }
```

`switch (err.type)` with `assertNever(err)` gives exhaustiveness checking —
adding a variant becomes a compile error until handled.

### 2. Real data before parser code

Twice now, a provider parser was written against an assumed wire format
(Kimi Connect-RPC, then an outdated ChatGPT schema) and was wrong. Rule:
**capture a real frame from the live site first**, encode it as a unit-test
fixture, then write the parser against it. The Qwen provider (verified SSE)
and the DeepSeek `-1`-fragment and ChatGPT `parts`/abort bugs are the model
to follow.

### 3. Idempotent, inspect-before-write edits

Scripts may re-run. Read before writing, anchor edits, never guess line
numbers, keep `ailib.Report` steps and `sys.exit(0 if r.all_ok else 1)`.

---

## Architecture (as of now)

```
Chrome page (MAIN world)          Chrome page (ISOLATED world)
  injected.ts                       content.ts
   - XHR hook                        - WS client (ws://localhost:5173/ws)
   - fetch hook (clone+salvage)      - provider registry dispatch
   - detectNetworkProvider           - DOM hydration (cold-load history)
   - dispatches bridge_generation_*  - forwards turns to daemon
        │                                    │
        └──────────── WebSocket ─────────────┘
                          │
                  server (Bun, :5173)
                  - wsHandlers: tab_connected / tab_chat_update / ui_*
                  - orchestrator: enqueueBatch → runner → formatter
                  - executes EXECUTE/WRITE/CD/DELETE in the tab's cwd
                  - submits results back into the page's prompt box
                  - SvelteKit UI (bridge.svelte.ts over /ui)
```

Two channels per tab: **extension** (`/ws`) and **UI** (`/ui`). All providers
are Chrome tabs — **except** `ailib.groq_*`, which is server-side/Python
(see Backlog: "Groq virtual tab").

### Providers

| Provider | Host | Transport | Parser |
|---|---|---|---|
| AI Studio | aistudio.google.com | XHR (Closure RPC) | `aistudio/networkParser.ts` |
| ChatGPT | chatgpt.com | fetch SSE (delta-v1 patches) | `chatgpt/networkParser.ts` |
| DeepSeek | chat.deepseek.com | fetch SSE (relative `-1` fragments) | `deepseek/networkParser.ts` |
| Qwen | chat.qwen.ai | fetch SSE (OpenAI-style, `phase`) | `qwen/networkParser.ts` |
| Kimi | www.kimi.com | **broken** — real transport is Connect-RPC over fetch; current code matches a non-existent endpoint | `kimi/networkParser.ts` (dead) |

Shared: `providers/shared/{composer.ts, markdown.ts}` (button detection,
DOM→Markdown). Parsers are pure functions `(raw: string) => string`, unit
tested from real captured frames.

---

## Done (recent, by commit)

- `90f7b98` salvage streamed bytes when the page aborts the fetch (ChatGPT
  "only user turns" root cause — full body arrived, then AbortError discarded it)
- `8adf279` vendored `core/` ADT library
- wired `core/` in: `@core/*` alias (tsconfig + Vite, both packages);
  `parseCommands`/`parseCommandsFromTurn`/`parseQwenSse`/`parseChatGptSse`/
  `parseDeepSeekSse` return `Except<tagged-union, …>`; the old
  `extract*TextFromSse`/`extractCommandsFrom*` wrappers were removed and
  callers migrated to the `Except` API
- refactor `90f7b98` fetch-spy salvage into a single `finish(abortErr?)`
  helper (one exit for clean + aborted streams; also fixes a latent
  double-`dispatch` when a `bridge_generation_*` listener threw)
- `9974131` ChatGPT: accept object-shaped `content.parts`
- `a9d7e95` Qwen provider (verified against live SSE)
- `fb6561d` fetch spy returns the original Response (abort-safe)
- `122d000` Kimi provider + shared helpers + DeepSeek THINK-leak fix
- `8b6edba` auto-exec: stop re-dispatching replayed history on reconnect
- dotfiles: `ailib` split into `ailib/lib/*` package; `groq_chat`/`groq_agent`

---

## Backlog (priority order)
- **(done)** **Emulated tool calling (`tool_calls`)** — shared parser `shared/toolCalls.ts` (fenced ```tool_calls JSON, XML/DSML, bare JSON), prompt injection `buildToolInstructions()`, and system-instruction section added (mirrors `opencode-deepseek`).

1. **(done)** **Wire `core/` into the codebase** — `@core/*` alias +
   `Except` return types on `shared/commandParser.ts` and the
   qwen/chatgpt/deepseek network parsers. Kimi was left unconverted and
   is now stripped (see #2).
2. **(done)** **Kimi: removed.** Files kept on disk (renamed `*.ts_`) so
   they are not compiled; the provider is no longer wired anywhere:
   `providers/registry.ts` no longer routes kimi hosts, `injected.ts`
   no longer detects `/ChatService/Chat` (kimi-specific code is commented
   out, not deleted), `manifest.json` no longer loads on kimi hosts. Do
   not re-enable without implementing the Connect-RPC transport.
3. **Groq virtual tab** — a daemon-only tab (`kind: "groq"`) where
   `submit_prompt` calls `groq_chat` (option 1) or `groq_agent` (option 2)
   server-side instead of forwarding to an extension. Needs: `TabSession`
   without an extension socket, `wsHandlers` branch, "New Groq Chat" button
   in `TopBar`, and results routing back into the conversation.
4. **(done)** **`parseCommandsFromTurn` positional-pairing bug** — fixed:
   pairing only when every trigger is a *bare* `EXECUTE` line
   (`EXEC_TRIGGER_RE`, i.e. nothing else on that line) AND
   `triggerLines.length === turn.codeBlocks.length`. Otherwise falls back
   to the synthesized path, where `parseCommands` enforces adjacency
   (EXECUTE on its own line immediately before the fence). Regression
   tests in `server/tests/commandParser.test.ts`.

---

## Known constraints / gotchas

- Chrome extension must be reloaded from `extension/dist` after rebuilds; the
  page then needs a refresh.
- `res.clone().body` reader can throw `AbortError` **after** delivering the full
  body (SPAs abort speculative requests) → always salvage partial `fullResponse`
  in the fetch-spy catch (done in `90f7b98`).
- Provider DOM selectors are best-effort and only affect *cold-load history*;
  live replies come from the network parsers.
- `noUncheckedIndexedAccess` is on in the extension — index into arrays with
  `?? fallback`.
- Daemon is single-process Bun; port 5173 (dev proxies an internal 18765).
```
