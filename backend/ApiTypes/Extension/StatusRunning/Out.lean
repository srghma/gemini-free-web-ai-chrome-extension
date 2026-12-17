module

public import TsJsonCodecExtra

@[expose] public section

namespace ApiTypes.Extension.StatusRunning

open TsJsonCodecExtra

structure StatusRunningOut where
  type : String
  timeout : Nat
  deriving Repr, BEq, Inhabited

private def relFile := "extension/status_running/out.ts"

def statusRunningOutNamed : TsNamedCodec StatusRunningOut :=
  named relFile "StatusRunningOut" <|
    object "StatusRunningOut" <|
      withTagField "status" "running" <|
        StatusRunningOut.mk
          <$> (·.type) ~: prop "type" string
          <*> (·.timeout) ~: prop "timeout" nat

def decls : List TsDecl := [statusRunningOutNamed.decl]

end ApiTypes.Extension.StatusRunning
