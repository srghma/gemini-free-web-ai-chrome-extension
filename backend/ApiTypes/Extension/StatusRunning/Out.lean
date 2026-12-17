module

public import TsJsonCodecExtra

@[expose] public section

namespace ApiTypes.Extension.StatusRunning

open TsJsonCodecExtra

structure StatusRunningOut where
  type : String
  timeout : Nat
  deriving Repr, BEq, Inhabited

def relFile_ApiTypes_Extension_StatusRunning_Out := "extension/status_running/out.ts"

def statusRunningOutNamed : TsNamedCodec StatusRunningOut :=
  named relFile_ApiTypes_Extension_StatusRunning_Out "StatusRunningOut" <|
    object "StatusRunningOut" <|
      withTagField "status" "running" <|
        StatusRunningOut.mk
          <$> (·.type) ~: prop "type" string
          <*> (·.timeout) ~: prop "timeout" nat

def decls : List TsDecl := [statusRunningOutNamed.decl]

end ApiTypes.Extension.StatusRunning
