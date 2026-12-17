module

public import TsJsonCodecExtra

@[expose] public section

namespace ApiTypes.Extension.SelectVariant

open TsJsonCodecExtra

structure SelectVariantOut where
  tabId : String
  variantIndex : Nat
  selectedText : String
  deriving Repr, BEq, Inhabited

def relFile_ApiTypes_Extension_SelectVariant_Out := "extension/select_variant/out.ts"

def selectVariantOutNamed : TsNamedCodec SelectVariantOut :=
  named relFile_ApiTypes_Extension_SelectVariant_Out "SelectVariantOut" <|
    object "SelectVariantOut" <|
      withTagField "command" "select_variant" <|
        SelectVariantOut.mk
          <$> (·.tabId) ~: prop "tabId" string
          <*> (·.variantIndex) ~: prop "variantIndex" nat
          <*> (·.selectedText) ~: prop "selectedText" string

def decls : List TsDecl := [selectVariantOutNamed.decl]

end ApiTypes.Extension.SelectVariant
