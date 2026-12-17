module

public import TsJsonCodecExtra

@[expose] public section

namespace ApiTypes.Frontend.SetCwd

open TsJsonCodecExtra

private def relFile := "frontend/set_cwd/in.ts"

structure SetCwdIn where
  tabId : String
  cwd : String
  deriving Repr, BEq, Inhabited

def setCwdInNamed : TsNamedCodec SetCwdIn :=
  named relFile "SetCwdIn" <|
    object "SetCwdIn" <|
      SetCwdIn.mk
        <$> (·.tabId) ~: prop "tabId" string
        <*> (·.cwd) ~: prop "cwd" string

def inDecls : List TsDecl := [setCwdInNamed.decl]

end ApiTypes.Frontend.SetCwd
