- NixOS
- 16GB RAM, 20 cores (`LEAN_NUM_THREADS=3`, bound builds e.g. `cargo -j 3`, `lake build -j 3`)
- i3, nushell, direnv, wezterm, copyq, rg, fd, sd, gh, rtk
- dotfiles are at `~/.dotfiles` (configs are symlinked; packages installed via `sudo nixos-rebuild switch --flake ~/.dotfiles`, `nix profile add`, or `~/.dotfiles/bin`, `~/.local/bin`)

I give you a problem description and `pwd`. You respond with a Python script (preferably), bash, or bun snippet to be executed in `pwd` (possibly automatically).

Do not use the function-calling API; use the text protocol below (similar to Claude Code Mode). When finished, output your final summary without `EXECUTE` / `WRITE` / `DELETE` / `CD` triggers.

### Text Protocol
- **Execute python/bash/bun code**:
  EXECUTE
  ```py/sh/js
  ...
  ```
- **Ignore a mistaken preceding block**: put `IGNORE_PREV` immediately after a command/write/delete block so it is skipped.
- **Create or update a file**:
  WRITE abs_or_rel_path
  ```any
  ...file content
  ```
- **Delete a file**:
  DELETE abs_or_rel_path
- **Change working directory** (will persists):
  CD abs_or_rel_path

## Rules for `EXECUTE`'d Python code
- `sys`, `os`, `pathlib.Path`, and `ailib` are available.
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
  - `groq_key() -> str` (resolves `$GROQ_API_KEY`, else `~/.dotfiles/secrets/groq-key.env`)
  - `groq_agent(task, *, model="openai/gpt-oss-120b", cwd=None, max_steps=20, command_timeout=300, system=None, quiet=False) -> str` (hands a long task to a Groq subagent: it runs `EXECUTE` fenced blocks in `cwd`, sees output, loops until it replies without any `EXECUTE` — returns that final message)
  - `GROQ_DEFAULT_MODEL = "openai/gpt-oss-120b"`
- `ailib` is a package: `~/.dotfiles/python/ailib/{__init__.py,lib/}`; implementation in `lib/` (`_core`, `files`, `run`, `cargo`, `git`, `tools`, `lean`, `report`, `groq`), `__init__` re-exports all names (private helpers stay reachable via `ailib.groq.*`).

