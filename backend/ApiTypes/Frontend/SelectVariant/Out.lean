module

public import TsJsonCodecExtra

@[expose] public section

namespace ApiTypes.Frontend.SelectVariant

open TsJsonCodecExtra

private def relFile := "frontend/select_variant/out.ts"

structure SelectVariantOut where
  ok : Bool
  deriving Repr, BEq, Inhabited

def selectVariantOutNamed : TsNamedCodec SelectVariantOut :=
  named relFile "SelectVariantOut" <|
    object "SelectVariantOut" <|
      SelectVariantOut.mk
        <$> (·.ok) ~: prop "ok" boolean

def outDecls : List TsDecl := [selectVariantOutNamed.decl]

end ApiTypes.Frontend.SelectVariant
