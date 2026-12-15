# HANDOFF 2 — state after Option C for fenced tool_calls

## TL;DR / most important finding

**`JsonScan.lean` was deleted, and it contained the XML/DSML markup tool-call
extraction too — not just JSON scanning.** `extractMarkupToolCalls`,
`extractMarkupToolCallsWithContent`, `findDsmlToolCalls`,
`parseToolCallsFromTokens`, `removeSpansText`, `removeOnceText`,
`findTagBlocks`, `findAttrName`, `parseXmlCalls`, `parseToolUseXml` were all
in that file and were NOT migrated anywhere (`rg` finds none of them now).

Consequence: `<antml:function_calls>`, `<tool_use>`, `<invoke>`,
`<function_calls>`, and DeepSeek DSML (`function<|tool_sep|>`) are no longer
parsed — they fall through as plain `- markdown` prose.

The golden files were regenerated during the session (`--regen`), so
**92/92 "pass" is currently misleading**: several goldens now encode that
regression. Before doing anything else, restore the golden expectations or
re-implement markup parsing (task section A) and then regenerate.

Verify with:
```bash
cd /home/srghma/projects/gemini-free-web-ai
git diff HEAD -- server/ai-responses-golden-files | less
git diff HEAD -- server/ai-responses-golden-files/toolcalls-anthropic-xml-antml/expected
git diff HEAD -- server/ai-responses-golden-files/toolcalls-dsml/expected
```

## What is actually done

### Done — Option C for fenced `tool_calls` (task section B.2)
- `CommandParser.lean`: added `mkToolCallsSegment`:
  - empty / `isEmptyToolCallJson` → `.error .emptyToolCalls`
  - `coerceCalls` + `toolCallsToEntries` → `.ok (.toolCalls nel)`
  - malformed → `.ok (.toolCalls ⟨.inr { path := [], name := none,
    reason := .malformedArguments }, []⟩)`
- `.toolCalls` source branch now just `pushSeg st (mkToolCallsSegment codeTrimmed)`.
- `.fenced` branch: if `langResolved == .toolCalls` → `mkToolCallsSegment`.
- All 8 goldens that were `- code(tool_calls)` now render structured
  (`- tool_calls` / `* execute(...)` / `! unsupported(...)`), and
  `rg -- '- code\(tool_calls\)'` returns none. Build green, 92/92.

### Done earlier (previous session, still in tree)
- `LenientJson.lean` (ParseIt JSON), `JsonToolProviders.lean`
  (`ExtractedToolCall` with parsed `Json`), `matchBracketArr` moved into
  `LenientJson`, callers re-pointed from `JsonScan` → `JsonToolProviders`,
  `RawToolCall`/`ParsedToolCalls` removed from `LexerTypes`.
- `LenientJson.jsonObjectCore` comma `lookAhead` fix; `JsonScan.lean` deleted
  (but see "most important finding" — that deletion dropped markup parsing).
- `Test.lean` runs the Spec suite; `def main` must stay top-level.
- `resolveCodeLanguage`/detectExecLang fallback for untagged fences.
- `parseTokensToResult` no longer reverses; `applyIgnorePrev` uses `back?`.

## Not done (from `SUBAGENT_TASK.md`)

### A. `MarkupToolCalls.lean` — MISSING (highest priority)
ParseIt-based XML/DSML extraction that must be recreated from the deleted
`JsonScan.lean` (or from git history: `git show HEAD:lean-server-parser-model/LeanServerParserModel/JsonScan.lean`
and the previous commit `f037cc8~1` / `14d5f74` has the original file).
Cases:
1. `<antml:function_calls>` / `<function_calls>` / `<tool_calls>` wrappers
   containing `<invoke name=...>` + `<parameter name=...>`.
2. bare `<invoke>`/`<function>`/`<tool>` + `<parameter>`.
3. `<tool_use><name>..</name><input|arguments|args>..</...></tool_use>`.
4. DSML `function<|tool_sep|>name {...}` / `<|tool▁sep|>`.
Wire into `CommandParser.flushProse` so XML/DSML become `.ok (.toolCalls ...)`
and surrounding prose stays `.ok (.markdown ...)`.
Goldens that must become structured again: toolcalls-anthropic-xml-antml,
-xml-bare-invoke, -xml-function-calls, -xml-tool-use, toolcalls-dsml.

### B.1 Multi-line prose bug — NOT fixed
`processToken` `.proseLine` still does `let st := flushProse st` before
`proseAcc.push text` → every prose line becomes its own `- markdown` segment.
Expected: accumulate consecutive `.proseLine` in `proseAcc`, skip leading blank
lines when `proseAcc.isEmpty`, trim trailing blanks in `flushProse` (internal
blank lines keep `\n\n` inside one `.markdown`). Affects
`escape-xml-prose-untouched` and multi-line prose around XML tool calls.

### B.3 markLinear/propagateMark in CommandParser — NOT done
Apply `(#[]).markLinear` + `Array.propagateMark` to `segmentsRev`, `proseAcc`,
`applyIgnorePrev`.

### C. Lexer bugs — NOT done / needs verification
1. `ignore-prev-pending-write`: on `.ignorePrev` clear `recentProseRev := []`.
2. `xml-inline-close-and-trailing`: in `.xml` mode when `tentativeClose` is
   `some snap`, also commit/resume on any directive (`parseDirectiveLine`),
   fence ```` ``` ````, `<CodeBlock>`, `tool_calls` header, and at EOF resume
   `loop (snap.lineIdx + 1)` instead of flushing trailing lines.
3. `toolcalls-qwen-truncated`: in `tryConsumeJsonBlock`, when `matchBracket`
   fails on unclosed `[`/`{` at EOF, try `parseJsonLenient` on slice to EOF
   and if `callsFromData` succeeds consume to EOF as `.toolCalls`.
4. Replace `matchBracketArr` + `normArr : Array Char` in `Lexer.lean` with
   `matchBracketFromSlice` from `LenientJson`; then delete `matchBracketArr`
   from `LenientJson`. Use `Array.markLinear`/`propagateMark` on `tokensRev`.

### D. Structural cleanup — NOT done
- Split `Lexer.lean` (~800 lines) into `LineParsers.lean` (ParseIt parsers for
  directives, `<EXECUTE>`, `<WRITE>`, `<CodeBlock>`, `<escape>`, fences,
  `detectCommentPath`) and a smaller `Lexer.lean` scanner. Drop dead
  `id : String` / `raw : String` fields from `ResponseToken`.
- Delete `LexerTypes.lean` and `StringUtils.lean`; migrate to stdlib
  (`String.trimAscii`, `String.toLower`, `String.splitOn`,
  `String.intercalate`, `String.dropPrefix?`).
- Remove dead `MdExtractor.parseMarkdownFilesFromTokens`.

### E. New golden edge cases — NOT done
Add:
- `toolcalls-fenced-malformed-json` (` ```tool_calls\n{not json\n``` ` →
  `- tool_calls\n  ! unsupported(path=$, reason=malformed_arguments)`)
- `toolcalls-fenced-empty` (` ```tool_calls\n[]\n``` ` → `! error(empty_tool_calls)`)
- `toolcalls-fenced-truncated` (` ```tool_calls\n[{"name":"bash","arguments":{"command":"echo ok"},\n``` `
  → `- tool_calls\n  * execute(bash)\n    | echo ok`)

## Conventions / tooling (important)

- Use `rg`, never `grep`.
- Search stdlib only under
  `~/.elan/toolchains/leanprover--lean4---v4.37.0/`.
- Chat protocol: respond only with `EXECUTE` or `WRITE <relpath>` blocks.
- Build: `cd lean-server-parser-model && LEAN_NUM_THREADS=3 lake build`.
- Tests: `lake exe lean-server-parser-model` (Spec runner, one `it` per golden
  dir in `../server/ai-responses-golden-files/`).
- Regen: `lake exe lean-server-parser-model --regen` — **always review
  `git diff -- server/ai-responses-golden-files/` after regen**, do not commit
  blindly (this is how the markup regression slipped in).

## Key Lean 4.37 gotchas (already hit)

- `def main` must be top-level, not inside `namespace` (else the exe falls back
  to `Lean.main` printing a `lean4export` JSON blob).
- `Test.lean` needs `open Spec` or `: Spec` in `do` resolves to the namespace.
- No `String.trim` → use `trimStr` / `String.trimAscii.toString`.
- `DirEntry` has no `isDir`; check `(e.root / e.fileName).isDir`.
- `FilePath.fileName : Option String`; `String.take` returns `String.Slice`.
- `Array.get!` needs `Inhabited`; `Except ErroredSegment Segment` has none →
  use `back?`.
- `Parser.parseSlice` / `Parser.parseString` must be called qualified (dot
  notation looks for `Function.parseSlice`).
- `Lean.Json` has no `Repr`; `ExtractedToolCall` derives only `BEq`.

## Recommended order for the next chat

1. `git diff HEAD -- server/ai-responses-golden-files` → identify regressed
   goldens; decide whether to restore HEAD or fix parser then regen.
2. Re-create `MarkupToolCalls.lean` (case A) and wire into `flushProse`.
3. Fix B.1 multi-line prose; apply markLinear (B.3).
4. Lexer fixes C1–C4 (replace matchBracketArr with matchBracketFromSlice).
5. Structural cleanup D.
6. Add E goldens; `lake build`; `--regen`; diff review; expect 95/95.
