I have lean4 in /home/srghma/projects/lean4

You can analyze it and /home/srghma/projects/gemini-free-web-ai/backend

 backend  lez . --recurse --color=never --icons=never --json --git-ignore --level=2 | lez-compact
./: AiResponseParser.lean, AiResponseParserSpec.lean, check-modules.py, Common.lean, GenerateGoogleAiFunctions.lean, lake-manifest.json, lakefile.toml, lean-toolchain, RawExecute.lean, README.md, Server.lean, ServerSpec.lean
  AiResponseParser/: AilibCommand.lean, CommandParser.lean, JsonToolProviders.lean, KnownCodeLanguages, LangDetect.lean, LenientJson.lean, Lexer, Lexer.lean, MdExtractor.lean, MultilineCodeBlocks.lean, ParseItExtra.lean, StringUtils.lean, ToolCallMapper.lean, Types, Types.lean, ValidFilePath.lean, ValidMinutesDuration.lean
  AiResponseParserSpec/: Golden, Main.lean, MdLangMd
  Common/: Exec.lean
  GenerateGoogleAiFunctions/: Elab.lean, Main.lean, ToJson.lean
  RawExecute/: Main.lean
  Server/: Config.lean, Http.lean, Main.lean, PidLock.lean, Queue.lean, Runner.lean, State.lean, Task.lean, Worker.lean
  ServerSpec/: Runner, Spec.lean
 backend  lez ./AiResponseParser/ --recurse --color=never --icons=never --json --git-ignore | lez-compact
AiResponseParser/: AilibCommand.lean, CommandParser.lean, JsonToolProviders.lean, LangDetect.lean, LenientJson.lean, Lexer.lean, MdExtractor.lean, MultilineCodeBlocks.lean, ParseItExtra.lean, StringUtils.lean, ToolCallMapper.lean, Types.lean, ValidFilePath.lean, ValidMinutesDuration.lean
  KnownCodeLanguages/: FromToFence.lean, LexSpec.lean, Types.lean
  Lexer/: Attrs.lean, Directives.lean, Fences.lean, ToolCalls.lean, Types.lean, XmlBlocks.lean
  Types/: FromString.lean, ToFromStringCommon.lean, ToString.lean, ToStringDoc.lean

by wring python script, I will put it into /home/srghma/projects/gemini-free-web-ai/backend/x.py and run as python3 /home/srghma/projects/gemini-free-web-ai/backend/x.py and return You result

python scripts can also import ailib which is available globally

## ailib.py API
- Logging: log_section(t), log_ok(m), log_warn(m), log_err(m)
- Files (1-indexed):
  - show_lines(path, from_line, to_line, numbered=False)
  - show_match(path, pattern, before=2, after=10, regex=False, numbered=False)
  - find_lines(path, pattern, regex=False) -> list[int], find_line(path, pattern, regex=False, unique=True) -> int
  - replace_lines(path, from_line, to_line, new_text, expect_start=None, expect_end=None)
  - remove_lines(path, from_line, to_line, expect_start=None, expect_end=None)
  - replace_between(path, start_anchor, end_anchor, new_text, inclusive=True)
  - replace_text(path, old, new, count=1) (<=5 lines / 200 chars), ensure_text(path, old, new, count=1)
  - replace_regex(path, pattern, repl, count=1), insert_before(path, anchor, text), insert_after(path, anchor, text)
  - write_new_file(path, content, skip_if_exists=False)
- Commands (strip ANSI, tail=0 for full output):
  - run(cmd, timeout=300, tail=30, env=None, check=False, strip_ansi=True, quiet=False) -> (rc, out)
  - git(*args, tail=30, check=False, rtk=None, quiet=False) (rtk=None auto-uses rtk for status/log/diff/commit/push/pull/fetch)
  - git_branch(), git_rev(ref="HEAD"), git_is_clean(), git_is_ancestor(anc, desc), temp_checkout(ref) (ctx mgr)
  - rg(*args, tail=30, check=False), fd(*args, tail=30, check=False)
  - gh(*args, tail=30, check=False, rtk=None, json_out=False) (json_out=True parses JSON)
  - cargo_test(pkgs, extra=None), cargo_build(release=True, pkgs=(), extra=None), cargo_check(pkgs, extra=None), cargo_clippy(pkgs, extra=None) (-j 3 via rtk)
  - rustfmt_check(*paths), patchelf_gui(binary="target/release/wezterm-gui")
