module

public import TsJsonCodecExtra

@[expose] public section

namespace ApiTypes.Frontend.ApplyExtract

open TsJsonCodecExtra

private def relFile := "frontend/apply_extract/out.ts"

structure ExtractApplyResultItem where
  relativePath : String
  ok : Bool
  output : String
  deriving Repr, BEq, Inhabited

structure ApplyExtractOut where
  results : Array ExtractApplyResultItem
  deriving Repr, BEq, Inhabited

def extractApplyResultItemNamed : TsNamedCodec ExtractApplyResultItem :=
  named relFile "ExtractApplyResultItem" <|
    object "ExtractApplyResultItem" <|
      ExtractApplyResultItem.mk
        <$> (·.relativePath) ~: prop "relativePath" string
        <*> (·.ok) ~: prop "ok" boolean
        <*> (·.output) ~: prop "output" string

def applyExtractOutNamed : TsNamedCodec ApplyExtractOut :=
  named relFile "ApplyExtractOut" <|
    object "ApplyExtractOut" <|
      ApplyExtractOut.mk
        <$> (·.results) ~: prop "results" (array extractApplyResultItemNamed.codec)

def outDecls : List TsDecl := [extractApplyResultItemNamed.decl, applyExtractOutNamed.decl]

end ApiTypes.Frontend.ApplyExtract
