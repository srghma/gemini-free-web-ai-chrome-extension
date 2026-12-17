module

public import TsJsonCodecExtra

@[expose] public section

namespace ApiTypes.Frontend.ApplyExtract

open TsJsonCodecExtra

def relFile_ApiTypes_Frontend_ApplyExtract_In := "frontend/apply_extract/in.ts"

structure ApplyExtractFileInput where
  relativePath : String
  content : String
  deriving Repr, BEq, Inhabited

structure ApplyExtractIn where
  tabId : String
  items : Array ApplyExtractFileInput
  deriving Repr, BEq, Inhabited

def applyExtractFileInputNamed : TsNamedCodec ApplyExtractFileInput :=
  named relFile_ApiTypes_Frontend_ApplyExtract_In "ApplyExtractFileInput" <|
    object "ApplyExtractFileInput" <|
      ApplyExtractFileInput.mk
        <$> (·.relativePath) ~: prop "relativePath" string
        <*> (·.content) ~: prop "content" string

def applyExtractInNamed : TsNamedCodec ApplyExtractIn :=
  named relFile_ApiTypes_Frontend_ApplyExtract_In "ApplyExtractIn" <|
    object "ApplyExtractIn" <|
      ApplyExtractIn.mk
        <$> (·.tabId) ~: prop "tabId" string
        <*> (·.items) ~: prop "items" (array applyExtractFileInputNamed.codec)

def inDecls : List TsDecl := [applyExtractFileInputNamed.decl, applyExtractInNamed.decl]

end ApiTypes.Frontend.ApplyExtract
