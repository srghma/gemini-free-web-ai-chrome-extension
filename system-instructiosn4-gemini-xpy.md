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
