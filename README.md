system-instruction.md is not used in server and extension and is used only for user

# Project & Session Restart Summary (`~/projects/gemini-free-web-ai`)

## Tooling & Commands
- **Repo**: `~/projects/gemini-free-web-ai` (`just all`, `just dev`, `just start`, `just fmt`)
- **Runtime**: NixOS, Bun 1.4.4, Python 3.14.10, Nushell (`~/.dotfiles/nushell/env.nu`)
- **Global `ailib.py`**: `~/.dotfiles/python/ailib.py` (`x.py` at repo root; `src/ailib.py` deleted).

## Project Structure
```text
shared/
  types.ts              # TabSessionDto, UiStateSnapshot (homeDir?), CodeBlockResultDto, ExtractedTurn
  commandParser.ts      # EXECUTE/WRITE/DELETE/CD parser; ALLOW_EMPTY_LANG_EXECUTE_BY_PROVIDER, getCommandParseOptions
  mdExtractor.ts        # File extraction & path detection from markdown
server/ (SvelteKit + Vite 8.4.2 + Bun WS/HTTP daemon, port 5173)
  src/cli.ts            # Prod server (port 5173)
  src/lib/server/
    env.ts, state.ts, types.ts, settings.ts, wsHandlers.ts, orchestrator.ts, runner.ts, formatter.ts, fsOps.ts
  src/lib/ui/
    bridge.svelte.ts    # WS client to /ui; homeDir, runningBlocks, codeResults, sendExecutionResults()
    uiConfig.svelte.ts  # Reactive UI/parsing config in localStorage (foldCodeBlocks, maxCodeLines=20, foldUserMessages, compactMode, allowEmptyLangExecuteDeepSeek/Google)
    markdown.ts         # splitMarkdownSegments()
  src/lib/components/
    TopBar.svelte, PwdBar.svelte, TurnCard.svelte, CodeBlockCard.svelte, PromptComposer.svelte, SettingsModal.svelte, ExtractModal.svelte, LogsDrawer.svelte, PreferenceVoteCard.svelte
  src/routes/+page.svelte
  tests/commandParser.test.ts
extension/ (Chrome MV3, @crxjs/vite-plugin, wsUrl ws://localhost:5173/ws)
  manifest.json         # Matches aistudio.google.com, chatgpt.com, chat.deepseek.com, www.deepseek.com
  src/
    content.ts          # WS bridge + MutationObserver DOM hydration + SPA URL watcher
    injected.ts         # MAIN world: unified XHR + fetch interception for all providers + window.__bridgeDebug
    providers/deepseek/{index.ts, networkParser.ts, promptBox.ts}
```
