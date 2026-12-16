Here are concrete architectural proposals for all three parts, grounded in the current `Codec` / `JsonCodec` design, `AiResponseParser/Types.lean`, the golden tests, and Lean 4's `Lean.Json.Parser` + `Std.Internal.Parsec.String`.

---

## Proposal 1: `backend/LenientJsonParser/` (Separate Library, Mimicking & Reusing `Lean.Json.Parser` + `Std.Internal.Parsec.String`)

### Should `LenientJson` be part of `JsonCodec`?
**No.** Keep `JsonCodec` and `LenientJsonParser` strictly separated:
- **`JsonCodec`**: pure structural bidirectional mapping `Lean.Json ↔ α` with typed `JsonDecodeError` paths (`atKey`, `atIndex`, `named`). It is shared by `Server`, `GenerateGoogleAiFunctions`, and `Types/JsonCodec.lean`, which should not depend on text scanning or LLM truncation recovery.
- **`LenientJsonParser`**: text-level parser `String / String.Slice → Option Lean.Json` (plus span extraction) that recovers malformed/truncated LLM JSON into a `Lean.Json` AST for `JsonToolProviders` and `CommandParser`.

### How Lean 4 implements `Lean.Json.Parser` (from `/home/srghma/projects/lean4`)
In `src/Lean/Data/Json/Parser.lean`:
- Built on `Std.Internal.Parsec` + `Std.Internal.Parsec.String` (`Parser α := Parsec (Sigma String.Pos) α`), walking UTF-8 `String.Pos` directly without `Char` array allocation.
- Key public reusable primitives in `Std.Internal.Parsec.String` and `Lean.Json.Parser`:
  - `Std.Internal.Parsec.String.ws` (zero-alloc whitespace skipping via `skipWs`)
  - `Std.Internal.Parsec.String.skipString`, `pchar`, `peek?`, `peek!`, `isEof`, `eof`, `any`, `attempt`
  - `Lean.Json.Parser.hexChar`, `finishSurrogatePair`, `escapedChar` (full `\uXXXX` + UTF-16 surrogate pair decoding!)
  - `Lean.Json.Parser.strCore` / `str`
  - `Lean.Json.Parser.num` (`numSign`, `nat`, `numWithDecimals`, `exponent` → constructs `Lean.JsonNumber` directly)
  - `Lean.Json.Parser.maxDepth` (`10000`)
- Builds `Json.obj (kvs : Std.TreeMap.Raw String Json)` directly instead of `Array (String × Json)` → `.toList` → `Json.mkObj`.

### Proposed `backend/LenientJsonParser/` layout
Add a new `[[lean_lib]] name = "LenientJsonParser"` in `backend/lakefile.toml` (independent of `AiResponseParser` and `JsonCodec`):

1. **`LenientJsonParser/Core.lean`**:
   - Use `Std.Internal.Parsec.String.Parser` instead of `ParseIt` (`CharIterator`) so we can **directly call `Std` & `Lean.Json.Parser` primitives**:
     - **Reuse `Std.Internal.Parsec.String.ws`** instead of custom `ParseItExtra.ws`.
     - **Reuse `Lean.Json.Parser.num`** directly instead of `LenientJson.lean`'s current double-parse (`jsonNumberCore` scanning digits + calling `Json.parse sl.copy` a second time).
     - **Reuse `Lean.Json.Parser.escapedChar`** (gains surrogate pairs `\uD800..\uDBFF` + `\uDC00..\uDFFF` handling, which current `LenientJson.lean` lacks!).
     - **Build `Std.TreeMap.Raw String Json` directly** (like `Lean.Json.Parser.objectCore`) instead of accumulating `Array (String × Json)` and converting via `.toList` + `Json.mkObj`.
     - **Port `maxDepth` guard** from `Lean.Json.Parser` to prevent stack overflow on pathological inputs.
   - Keep/refine the LLM recovery rules proven by golden tests (`toolcalls-qwen-malformed-fenced`, `toolcalls-fenced-truncated`):
     - **Fast path**: `Json.parse raw` first; only invoke the lenient parser on error.
     - **Lenient string (`strLenient`)**: reuse `Lean.Json.Parser.escapedChar`, optionally allow raw `\t`/`\n` or unclosed string at EOF, or wrap `attempt Lean.Json.Parser.str`.
     - **Trailing commas** in arrays and objects (`[1, 2,]`, `{"a": 1,}`).
     - **Auto-close at EOF** for truncated streams (`[{"name":"bash","arguments":{"command":"echo ok"},`).
     - **`inArray` missing-`}` recovery** (`[{"a":1, {"b":2}]` — closes an object on `,` followed by `{`, `[`, or `]`, or directly on `]`).
     - **Duplicate keys**: `kvs.insert k v` (last-wins, instead of `Lean.Json.Parser`'s duplicate-key failure).
     - **Top-level comma-separated sequence** (`{"a":1}, {"b":2}` → `Json.arr #[...]`).

2. **`LenientJsonParser/Spans.lean`** (replaces `jsonBlockSpans` / `jsonBlocks`):
   - Extract balanced `{...}` / `[...]` spans using `String.Pos` (or `Std.Internal.Parsec.String`), removing `AiResponseParser.ParseItExtra` dependency from JSON parsing.

3. **`backend/AiResponseParser/LenientJson.lean`**:
   - Either remove and re-export `LenientJsonParser` in `AiResponseParser`, or keep as a thin compatibility shim (`export LenientJsonParser (parseJsonSafe parseJsonLenient jsonBlocks jsonBlockSpans JsonSpan)`).

---

## Proposal 2: Complete `JsonCodec` Refactor of `backend/AiResponseParser/JsonToolProviders.lean`

### Gaps in current `JsonToolProviders.lean`
- Already has `argsJsonCodec`, `extractedToolCallCodec`, `rawFnPayloadCodec`, `rawToolItemCodec`, **but** still falls back to manual JSON traversal (`getField?`, `getArr?`, `getNonEmptyStr?`, `getBool?`, `isJsonObj`, `isJsonArr`) and imperative `foldl` loops in `collectFromArray` and `callsFromDataRem` for all provider envelopes.
- Manually threads `basePath : JsonPath` alongside traversal.

### Proposed changes

#### A. Small generic combinators in `JsonCodec/Basic.lean` (or `JsonCodec/Combinators.lean`)
1. **`oneOf` / `<|>` usage**: `Codec` already has `OrElse (Codec m rawIn rawOut valIn valOut)` in `Codec.lean:32`, and `Except JsonDecodeError` has `OrElse`. Add:
   ```lean
   def oneOf {α : Type} (cs : List (JsonCodec α)) : JsonCodec α
   ```
   (encoding via the first codec or canonical representation, decoding by trying each in order).
2. **Path-tracking codec support (`ReaderT JsonPath` via `Codec.hoist`)**:
   - `JsonDecodeError` only carries `JsonPath` on *failure*, whereas `ExtractedToolCall` needs `basePath : JsonPath` on *success* (so `ToolCallMapper` can report `$[1].arguments` in `UnsupportedToolCommand`).
   - Instead of rewriting `JsonCodec` or manually passing `basePath` everywhere, use `Codec.hoist` (`Codec.lean:67`) into `ReaderT JsonPath (Except JsonDecodeError)`:
     ```lean
     abbrev PathJsonCodec (α : Type) :=
       Codec (ReaderT JsonPath (Except JsonDecodeError)) Json Json α α
     ```
     with helpers:
     - `inKey (k : String) (c : PathJsonCodec α) : PathJsonCodec α` (extracts prop `k`, appends `.key k` to `JsonPath`)
     - `inFirstKey (keys : List String) (c : PathJsonCodec α) : PathJsonCodec α` (tries alias keys and appends whichever `k` matched)
     - `inArrayCollect (c : PathJsonCodec (List α)) : PathJsonCodec (List α)` (iterates array elements appending `.index idx` to `JsonPath`, collecting successes)
     - `currentPath : PathJsonCodec JsonPath` (reads `ask`)

#### B. Replace all raw `Json` accessors in `JsonToolProviders.lean` with `JsonCodec`
1. **Delete** `getField?`, `getArr?`, `getNonEmptyStr?`, `getBool?`, `isJsonObj`, `isJsonArr` from `JsonToolProviders.lean`.
2. **Filter `nonToolBlockTypes` inside the codec** using `prismaticCodec` (or `guard` on `rawToolItemCodec`):
   - `toolItemCodec : PathJsonCodec ExtractedToolCall` reads `currentPath` directly into `ExtractedToolCall.basePath`, validates `type? ∉ nonToolBlockTypes`, resolves `name? := raw.name? <|> raw.fn?.bind (·.name?)` and `args := (raw.args? <|> raw.fn?.bind (·.args?)).getD (.mkObj [])`.
   - `toolItemAllowMissingNameCodec` (for explicit `tool_calls` / `tool_call` / `calls` arrays or top-level arrays where `name` may be missing so `ToolCallMapper` can emit `missingArgument "name"`).
3. **Model provider envelopes declaratively** (bounded by `remDepth : Nat`, avoiding `partial`):
   - `openAiChoiceCodec`: tries `inKey "message"`, falls back to `inKey "delta"`, falls back to self.
   - `geminiCandidateCodec`: tries `inKey "content"`, falls back to self.
   - `providerEnvelopeCodec (remDepth : Nat) : PathJsonCodec (List ExtractedToolCall)` using `<|>` / `oneOf`:
     1. Top-level array (`inArrayCollect ...` with `allowMissingName := true`)
     2. OpenAI `choices` (`inKey "choices" (inArrayCollect openAiChoiceCodec)`)
     3. Gemini `candidates` (`inKey "candidates" (inArrayCollect geminiCandidateCodec)`)
     4. Explicit tool containers (`inFirstKey ["tool_calls", "tool_call", "calls"] ...`)
     5. Other containers (`function_call`, `functionCall`, `output`, `content`, `parts`, `message`)
     6. Direct `toolItemCodec` (wrapped as `[item]`)
4. **Update `isEmptyToolCallJson`** to use a tiny `JsonCodec` (`jarray` emptiness or `propOptionalFirst ["tool_calls", "tool_call", "calls", "function_calls"] jarray` emptiness) rather than `getField?`.

---

## Proposal 3: Complete `JsonCodec` Refactor of `backend/AiResponseParser/ToolCallMapper.lean`

### Current blockers & issues in `ToolCallMapper.lean`
1. **Currently fails `lake build`**: still uses `Sum ToolCommand UnsupportedToolCommand` and `NonEmptyString`, whereas `Types.lean` now expects:
   - `Except UnsupportedToolCommand ToolCommand`
   - `NonEmptyStringSlice` for `Command.execute` / `Command.write` code and `UnsupportedToolReason` (`unknownTool`, `missingArgument`, `invalidArgument`)
   - `String.Slice` for `UnsupportedToolCommand.name` and `UnsupportedToolReason.invalidFilePath`
   - `MaybeLang` for `Command.write`
   - (`AilibCommand` still uses `NonEmptyString`, so `ToolCallMapper` has to handle both `NonEmptyStringSlice` and `NonEmptyString`).
2. **470+ lines of manual JSON inspection** (`pickAnyStrKey`, `pickNonEmptyStrKey`, `pickNat`, `pickBool`, `pickStringList`, `pickValidPath`, `pickOptionalValidPath`) and a giant `if / else if` chain.

### Proposed changes

#### A. Add alias-preserving & error-preserving `JPropCodec` combinators in `JsonCodec/Basic.lean` (or `JsonCodec/ToolArgs.lean`)
Note why existing `propOptionalFirst` (`JsonCodec/Basic.lean:178`) **cannot** be used directly for required/validated tool arguments: `propOptionalFirst` swallows decode errors (`| .error _ => none`). For tool arguments, if `"path": ""` is present, we need `atKey "path"` with the validation error, NOT `missingValue`.

Add these combinators to `JsonCodec`:
1. **`propAlias {α} (canonicalKey : String) (aliases : List String) (c : JsonCodec α) : JPropCodec α`**
   - Searches `canonicalKey :: aliases` for the first present key `k` in `.obj m`.
   - If none present → `.error (.atKey canonicalKey .missingValue)`.
   - If `k` is present → `mapDecodeErr (.atKey k) (c.decode v)` (error path preserves the **actual key name used by the LLM**, matching `pickValidPath`!).
2. **`propAliasOptional {α} (keys : List String) (c : JsonCodec α) : JPropCodec (Option α)`**
   - Same lookup, returns `.ok none` if no key is present; propagates `atKey k` errors if present (unlike `propOptionalFirst`).
3. **`propAliasDefault {α} (canonicalKey : String) (aliases : List String) (defaultVal : α) (c : JsonCodec α) : JPropCodec α`**
   - Decodes first present key, or returns `defaultVal` if none exist.
4. **Domain-specific tagged codecs** (so `JsonDecodeError` carries exact validation failure semantics without changing `JsonDecodeError` if we want to keep `JsonCodec/Error.lean` minimal—or by adding a `.custom` / `named` convention):
   - **`nonEmptyCodeSliceCodec`** (`named "EmptyCode"` around `nonEmptyStringSliceCodec` — distinguishes empty `""` code from non-string type mismatches).
   - **`validFilePathCodec`** (already exists in `ValidFilePath/JsonCodec.lean`, wrapped in `.named "ValidFilePath"`).
   - **`validMinutesDurationCodec`** (already exists in `ValidMinutesDuration/JsonCodec.lean`, wrapped in `.named "ValidMinutesDuration"`).
   - **`lenientNatCodec` / `lenientBoolCodec` / `lenientStringListCodec`** (or strict `nat`/`boolean`/`list string` matching current `pickNat`/`pickBool`/`pickStringList` behavior: e.g., `pickNat` currently ignores non-nat values and falls back to default, which can be modeled explicitly via `propOptionalFirst` for optional/defaulted args!).

#### B. Clean `JsonDecodeError → UnsupportedToolCommand` translator
Write a single pure mapping function:
```lean
def jsonDecodeErrorToUnsupported
    (basePath : JsonPath) (rawName : String.Slice) (err : JsonDecodeError) :
    UnsupportedToolCommand
```
This walks `.atKey k inner` / `.atIndex i inner` / `.named tag inner` starting from `basePath ++ [.key "arguments"]`:
- `.atKey k .missingValue` → `path := curPath`, `reason := .missingArgument k` (matches `$[1].arguments` in `toolcalls-unrecognized-and-bad-args/expected`!).
- `.named "ValidFilePath" (.unexpectedValue (.str raw))` → `path := curPath`, `reason := .invalidFilePath raw.toSlice`.
- `.named "EmptyCode" (.unexpectedValue (.str ""))` → `path := curPath`, `reason := .emptyCode`.
- `.named "ValidMinutesDuration" _` → `path := curPath`, `reason := .invalidArgument "timeout" "duration between 1m and 1440m"`.
- Root `.typeMismatch "Object"` → `path := basePath ++ [.key "arguments"]`, `reason := .malformedArguments`.
- Fallback `.typeMismatch expected` / `.unexpectedValue _` → `reason := .invalidArgument lastKey expected`.

This eliminates **100%** of manual `mkErr` / `pickValidPath` / `pickOptionalValidPath` error plumbing while preserving exact golden-test paths (`$[0]`, `$[1].arguments`, `$[1].arguments.<key>`).

#### C. Declarative per-tool `JsonCodec ToolCommand` registry
Split `ToolCallMapper.lean` into clean, small codecs (or a helper module `AiResponseParser/ToolCallCodecs.lean`):
1. **Shared key-list constants**: `pathKeys`, `writeContentKeys`, `cdPathKeys`, `listPathKeys`, `editOldKeys`, `editNewKeys`, `patternKeys` (unchanged).
2. **Core tool codecs**:
   - `execLangToolCodec (lang : ExecutableByServerCodeLang) (argKeys : List String) (reqKey : String) : JsonCodec ToolCommand`
     Uses `propAlias reqKey argKeys nonEmptyCodeSliceCodec` and `propAliasDefault "timeout" [] ValidMinutesDuration.default1h validMinutesDurationCodec`.
   - `writeToolCodec`: `propAlias "path" pathKeys validFilePathCodec`, `propAlias "content" writeContentKeys nonEmptyCodeSliceCodec`, `propAliasDefault "language" ["lang"] (.known (.nonExecutable .text)) maybeLangInputCodec`.
   - `deleteToolCodec`, `cdToolCodec`.
3. **Compatibility / Agentic alias codecs**:
   - `readToolCodec` (`showLines` with `from_line`/`offset`/`start_line`, `to_line`/`end_line`, `limit` arithmetic, `numbered`).
   - `editToolCodec` (`replaceText` with `count` / `replace_all` / `replaceAll`).
   - `grepToolCodec` (`rg` from either `args` or `pattern` + `path`).
   - `globToolCodec` (`fd` from either `args` or `pattern` + `path`).
   - `listDirToolCodec`, `pwdToolCodec`.
4. **Native `ailib` tool codecs**:
   - Each `AilibCommand` variant gets a concise `JsonCodec.object` codec using `propAlias` / `propAliasDefault` / `propOptionalFirst` (snake_case LLM keys + defaults matching `AilibCommand.lean`, distinct from `AilibCommand/JsonCodec.lean` which remains the canonical internal camelCase tagged-sum codec).
   - Note: `lean_lsp`'s `arguments` field uses `Codec.dimap`/`Codec.codec'` on `JsonCodec.json` (`some ∘ Json.compress`).
5. **Dispatch via `Std.HashMap String (JsonCodec ToolCommand)`**:
   - Build a `toolRegistry : Std.HashMap String (JsonCodec ToolCommand)` mapping every canonical tool name and alias (`"bash"`, `"shell"`, `"write_file"`, ..., `"groq_agent"`) to its codec.
   - `toolCallToEntry (call : ExtractedToolCall) : Except UnsupportedToolCommand ToolCommand` becomes ~15 lines:
     1. Validate non-empty `call.name.trimAscii` (else `.error { path := call.basePath, name := call.name.trimAscii, reason := .missingArgument "name" }`).
     2. Lookup `toLowerAscii rawName` in `toolRegistry` (else `.error { path := call.basePath, name := rawName, reason := .unknownTool nameSlice }`).
     3. Run `codec.decode call.args`; on `.error e`, map via `jsonDecodeErrorToUnsupported call.basePath rawName e`.

### Note on `CommandParser.lean` sync
`CommandParser.lean` currently still references pre-refactor types (`Sum ToolCommand UnsupportedToolCommand`, `MaybeExecLang`, `NonEmptyString` for `Command`, `UnsupportedToolCommand.name := none`). When implementing these proposals, update `mkToolCallsSegment` / `xmlInvokesToCalls` in `CommandParser.lean` to match `Except UnsupportedToolCommand ToolCommand` and `String.Slice`.

---

## Recommended Implementation Order
1. **Phase 1 (`JsonCodec` additions)**: Add `propAlias`, `propAliasOptional`, `propAliasDefault`, `oneOf`, and `PathJsonCodec` (`ReaderT JsonPath` helpers) in `JsonCodec/`.
2. **Phase 2 (`ToolCallMapper.lean`)**: Refactor `ToolCallMapper.lean` to `Except` + `NonEmptyStringSlice` + `JsonCodec` tool registry + `jsonDecodeErrorToUnsupported`; verify `lake build AiResponseParser.ToolCallMapper`.
3. **Phase 3 (`JsonToolProviders.lean` + `CommandParser.lean`)**: Replace manual JSON traversal in `JsonToolProviders.lean` with `PathJsonCodec` provider codecs; align `CommandParser.lean`; run `ai-response-parser-spec` to confirm all 28+ `toolcalls-*` golden tests pass unchanged.
4. **Phase 4 (`LenientJsonParser/`)**: Extract and rewrite `LenientJson.lean` into `backend/LenientJsonParser/` on `Std.Internal.Parsec.String` reusing `Lean.Json.Parser.{num, escapedChar, maxDepth}` and `Std.TreeMap.Raw`, then re-run `ai-response-parser-spec`.
