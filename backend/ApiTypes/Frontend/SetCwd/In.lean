module

public import TsJsonCodecExtra

@[expose] public section

namespace ApiTypes.Frontend.SetCwd

open TsJsonCodecExtra

def relFile_ApiTypes_Frontend_SetCwd_In := "frontend/set_cwd/in.ts"

structure SetCwdIn where
  tabId : String
  cwd : String
  deriving Repr, BEq, Inhabited

def setCwdInNamed : TsNamedCodec SetCwdIn :=
  named relFile_ApiTypes_Frontend_SetCwd_In "SetCwdIn" <|
    object "SetCwdIn" <|
      SetCwdIn.mk
        <$> (·.tabId) ~: prop "tabId" string
        <*> (·.cwd) ~: prop "cwd" string

def inDecls : List TsDecl := [setCwdInNamed.decl]

end ApiTypes.Frontend.SetCwd
