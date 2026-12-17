module

public import TsJsonCodecExtra

@[expose] public section

namespace ApiTypes.Frontend.SelectVariant

open TsJsonCodecExtra

private def relFile := "frontend/select_variant/in.ts"

structure SelectVariantIn where
  tabId : String
  variantIndex : Nat
  deriving Repr, BEq, Inhabited

def selectVariantInNamed : TsNamedCodec SelectVariantIn :=
  named relFile "SelectVariantIn" <|
    object "SelectVariantIn" <|
      SelectVariantIn.mk
        <$> (·.tabId) ~: prop "tabId" string
        <*> (·.variantIndex) ~: prop "variantIndex" nat

def inDecls : List TsDecl := [selectVariantInNamed.decl]

end ApiTypes.Frontend.SelectVariant
