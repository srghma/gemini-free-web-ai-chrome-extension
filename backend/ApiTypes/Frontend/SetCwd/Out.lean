module

public import TsJsonCodecExtra

@[expose] public section

namespace ApiTypes.Frontend.SetCwd

open TsJsonCodecExtra

def relFile_ApiTypes_Frontend_SetCwd_Out := "frontend/set_cwd/out.ts"

structure SetCwdOut where
  ok : Bool
  tabId : String
  cwd : String
  error : String := ""
  deriving Repr, BEq, Inhabited

def setCwdOutNamed : TsNamedCodec SetCwdOut :=
  named relFile_ApiTypes_Frontend_SetCwd_Out "SetCwdOut" <|
    object "SetCwdOut" <|
      SetCwdOut.mk
        <$> (·.ok) ~: prop "ok" boolean
        <*> (·.tabId) ~: prop "tabId" string
        <*> (·.cwd) ~: prop "cwd" string
        <*> (·.error) ~: propDefaultReq "error" "" string

def outDecls : List TsDecl := [setCwdOutNamed.decl]

end ApiTypes.Frontend.SetCwd
