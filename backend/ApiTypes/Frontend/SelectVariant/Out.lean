module

public import TsJsonCodecExtra

@[expose] public section

namespace ApiTypes.Frontend.SelectVariant

open TsJsonCodecExtra

def relFile_ApiTypes_Frontend_SelectVariant_Out := "frontend/select_variant/out.ts"

structure SelectVariantOut where
  ok : Bool
  deriving Repr, BEq, Inhabited

def selectVariantOutNamed : TsNamedCodec SelectVariantOut :=
  named relFile_ApiTypes_Frontend_SelectVariant_Out "SelectVariantOut" <|
    object "SelectVariantOut" <|
      SelectVariantOut.mk
        <$> (·.ok) ~: prop "ok" boolean

def outDecls : List TsDecl := [selectVariantOutNamed.decl]

end ApiTypes.Frontend.SelectVariant
