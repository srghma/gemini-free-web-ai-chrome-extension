module

public import TsJsonCodecExtra

@[expose] public section

namespace ApiTypes.Frontend.SetCwd

open TsJsonCodecExtra

private def relFile := "frontend/set_cwd/out.ts"

structure SetCwdOut where
  ok : Bool
  tabId : String
  cwd : String
  error : String := ""
  deriving Repr, BEq, Inhabited

def setCwdOutNamed : TsNamedCodec SetCwdOut :=
  named relFile "SetCwdOut" <|
    object "SetCwdOut" <|
      SetCwdOut.mk
        <$> (·.ok) ~: prop "ok" boolean
        <*> (·.tabId) ~: prop "tabId" string
        <*> (·.cwd) ~: prop "cwd" string
        <*> (·.error) ~: propDefaultReq "error" "" string

def outDecls : List TsDecl := [setCwdOutNamed.decl]

end ApiTypes.Frontend.SetCwd
