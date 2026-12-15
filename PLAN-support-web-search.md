## Summary of Work Done

### 1. Installed `ddgs` in Nix profile
- Installed `nixpkgs#python314Packages.ddgs` (v9.16.1, includes `click`, `lxml`, `primp`) via `nix profile add nixpkgs#python314Packages.ddgs`.
- Available at `/home/srghma/.nix-profile/bin/ddgs` (symlinked to `/nix/store/s1k7sc57v6rv2m4libqsv4yfcq8w3fsy-python3.14-ddgs-9.16.1/bin/ddgs`).

### 2. Added `web_search` helpers to `~/.dotfiles/python/ailib`
- Created `/home/srghma/.dotfiles/python/ailib/lib/web.py` with `web_search`, `web_search_many`, and `format_web_search`.
  - Dynamically resolves `ddgs` site-packages from `.ddgs-wrapped` when running under `.venv` (`python3` in `/home/srghma/projects/gemini-free-web-ai/.venv/bin/python3` does not otherwise see Nix `site-packages`).
  - Normalizes Mojeek relative `/go/...` links to `https://www.mojeek.com/go/...`.
  - Currently tries `ddgs` backends in order: `yahoo` -> `auto` -> `brave,startpage,duckduckgo,mojeek,wikipedia`.
- Updated `/home/srghma/.dotfiles/python/ailib/__init__.py` to export `from .lib.web import *`.

### 3. Inspected `/home/srghma/projects/gemini-free-web-ai` (no files modified in the repo yet)
- **`shared/toolCalls.ts`**: Already parses bare JSON arrays, fenced ` ```tool_calls ` / ` ```json `, fenceless `tool_calls`, XML `<invoke>`/`<tool_use>`, and Gemini `functionCall` payloads into `ToolCall[]`.
- **`shared/toolCallMapper.ts`**: Maps `ToolCall` -> `Except<ToolCallMapError, ParsedCommand>`. Agentic tools (`read_file`, `edit_file`, `list_dir`, `grep`, `glob`, `pwd`) use `pyJsonCmd(payload, body)` (`lang: "python"`).
- **`server/src/lib/server/runner.ts` & `env.ts`**: Prepends `import os, sys, ailib\nfrom pathlib import Path\n` to every Python execution and adds `~/.dotfiles/python` to `PYTHONPATH` and `~/.nix-profile/bin` to `PATH`.
- **`shared/toolCallSchemas.ts` & `google-ai-functions.json`**: `CANONICAL_TOOL_DECLARATIONS` is synced to `google-ai-functions.json` via `just gen-functions` (`./gen-google-ai-functions.ts`) and also imported by `extension/aistudio-select-system-instruction-on-enter-chrome-extension-src/{content,popup}.ts`.
- **`server/tests/toolCalls.test.ts`**: Enforces `google-ai-functions.json` == `CANONICAL_TOOL_DECLARATIONS` and tests mapping every declared tool (`required` fields currently default to `"x"` in the test loop, which needs `ARRAY` handling for `queries`).
- **`shared/commandParser.ts` & `server/src/lib/components/CodeBlockCard.svelte`**: Automatically support new tools once mapped by `toolCallMapper.ts`.

### 4. Search Backend Findings (tested from this machine / Cambodia IP)
- Plain `urllib`/`curl` is blocked or degraded on DuckDuckGo (`202` anomaly challenge), Brave (`429`), Startpage (Anubis JS PoW), Mojeek (`403` on quoted queries), and Bing (returns unrelated results without session/cookies).
- `ddgs` `yahoo` engine returned 5/5 accurate results (including direct PDF URLs) for all 5 target queries in one run, but hit transient `500` / `peer closed connection without sending TLS close_notify` (`h2_client.pool`) when called repeatedly.
- In `ddgs` 9.16.1, `google`, `bing`, and `yandex` have `disabled = True` in `ddgs/engines/`, so `-b google` silently falls back to `auto`.
- `primp.Client(impersonate="chrome_131")` failed with `Invalid impersonate: "chrome_131"` in `primp` 2.0.1.
- Open academic APIs that returned `200` directly without keys: OpenAlex (`api.openalex.org/works`), Crossref (`api.crossref.org/works`), arXiv HTTPS (`export.arxiv.org/api/query`), HAL (`api.archives-ouvertes.fr/search/`).

---

## Plan for Next Chat

1. **Make `ailib.lib.web` (`/home/srghma/.dotfiles/python/ailib/lib/web.py`) reliable across transient `ddgs`/Yahoo errors**:
   - Inspect `primp` 2.0.1 supported impersonation profiles / `ddgs`'s `HttpClient` (`ddgs/http_client.py`) and see why Yahoo threw `unexpected-eof` (e.g., retry with fresh `DDGS()` client / backoff, or test `curl-impersonate` / `primp` / fallback to OpenAlex+Crossref+arXiv when general engines fail).
   - Verify `python3 -c 'import ailib; ...'` reliably returns non-empty results for all 5 queries in the prompt as well as general queries.

2. **Add `web_search` schema to `/home/srghma/projects/gemini-free-web-ai/shared/toolCallSchemas.ts` and regenerate `google-ai-functions.json`**:
   - Add `items?: GeminiParamProperty;` to `GeminiParamProperty`.
   - Add `web_search` to `CANONICAL_TOOL_DECLARATIONS` (`queries: ARRAY` of `STRING`, optional `max_results: INTEGER`, `required: ["queries"]`).
   - Run `just gen-functions` in `/home/srghma/projects/gemini-free-web-ai`.

3. **Add `web_search` mapping to `/home/srghma/projects/gemini-free-web-ai/shared/toolCallMapper.ts`**:
   - Add `WEB_SEARCH_TOOLS` (`web_search`, `search_web`, `internet_search`, `google_search`, `ddg_search`, `duckduckgo_search`, `bing_search`, `search`).
   - Accept `queries` (`string[]` or `string`) as well as singular/alias keys (`query`, `q`, `search_query`, `search_queries`, `keywords`, `terms`), plus optional `max_results` (`max_results`, `num_results`, `limit`, `count`), `region`, `timelimit` (`timelimit`, `time_limit`, `recency`), and `backend` (`backend`, `engine`).
   - Return `{ type: "missing-argument", tool: rawName, argument: "queries" }` if no non-empty queries are provided.
   - Map to `pyJsonCmd(...)` calling `ailib.web_search_many(...)` and `print(ailib.format_web_search(_res))`.

4. **Update tests & verify**:
   - Update `server/tests/toolCalls.test.ts`:
     - Handle `ARRAY` properties in the `CANONICAL_TOOL_DECLARATIONS` loop (`["x"]`).
     - Add unit tests for the exact 5-query `web_search` payload (bare JSON, fenced ` ```tool_calls `, Gemini `functionCall`), singular `query` alias, `max_results`, and missing/empty `queries` error.
   - Run `just all` in `/home/srghma/projects/gemini-free-web-ai` (`ext-lint`, `ext-test`, `ext-build`, `srv-check`, `srv-lint`, `srv-test`, `srv-build`).
   - Test `./ai-execute --dry-run` and live `./ai-execute` on the exact `web_search` payload from the prompt.

---

## Context to Copy into the New Chat

- **Goal**: Add `web_search` tool support to `/home/srghma/projects/gemini-free-web-ai` (and finish hardening `~/.dotfiles/python/ailib/lib/web.py`).
- **Already done**:
  - `nix profile add nixpkgs#python314Packages.ddgs` is installed (`/home/srghma/.nix-profile/bin/ddgs`).
  - `/home/srghma/.dotfiles/python/ailib/lib/web.py` exists and is exported from `/home/srghma/.dotfiles/python/ailib/__init__.py`, but needs reliability hardening against Yahoo `unexpected-eof` / rate-limits.
  - `/home/srghma/projects/gemini-free-web-ai` is currently unmodified (`git status` clean).
- **Target test payload**:
  ```json
  [
    {
      "name": "web_search",
      "arguments": {
        "queries": [
          "\"Bounded linear types in a resource semiring\" Dan Ghica pdf",
          "\"A core quantitative coeffect calculus\" Aloïs Brunel pdf",
          "\"A semantic account of metric preservation\" Arthur Azevedo de Amorim pdf",
          "\"Generalized bounded linear logic and its categorical semantics\" Yōji Fukihara pdf",
          "\"Vilem-Benjamin Liepelt\" \"Danielle Marshall\" \"Dominic Orchard\" 2025 pdf"
        ]
      }
    }
  ]
  ```
- **Target files to edit next**:
  1. `/home/srghma/.dotfiles/python/ailib/lib/web.py`
  2. `/home/srghma/projects/gemini-free-web-ai/shared/toolCallSchemas.ts`
  3. `/home/srghma/projects/gemini-free-web-ai/google-ai-functions.json` (via `just gen-functions`)
  4. `/home/srghma/projects/gemini-free-web-ai/shared/toolCallMapper.ts`
  5. `/home/srghma/projects/gemini-free-web-ai/server/tests/toolCalls.test.ts`
