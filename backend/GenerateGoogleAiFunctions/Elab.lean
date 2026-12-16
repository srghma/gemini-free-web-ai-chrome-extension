import Lean
import AiResponseParser.Types

open Lean

namespace GenerateGoogleAiFunctions


partial collectFields : Expr → Array (Name × Expr)
  | .forallE name domain body _ =>
      #[(name, domain)] ++ collectFields body
  | _ => #[]

lastName : Name → String
  | .str _ name => name
  | .num _ number => toString number
  | .anonymous => ""

snakeCase (value : String) : String := Id.run do
  let mut result := ""
  for c in value.toList do
    if c.isUpper then
      result := result.push '_'
      result := result.push c.toLower
    else
      result := result.push c
  return result

private def stripOptional : Expr → Expr
  | .app (.app (.const ``optParam _) typ) _ => stripOptional typ
  | .app (.const ``Option _) typ => stripOptional typ
  | typ => typ

isOptionalParam (typ : Expr) : Bool :=
  match typ with
  | .app (.app (.const ``optParam _) _) _ => true
  | .app (.const ``Option _) _ => true
  | _ => false

/-- Whether an elaborated field type represents a proof rather than data. -/
private def isProofLikeType (typ : Expr) : Bool :=
  let (name, _) := typ.getAppFnArgs
  name == ``Not || name == ``And || name == ``Or ||
  name == ``Iff || name == ``Eq || name == ``HEq ||
  name == ``False || name == ``True ||
  name == ``Exists

/--
Unfold reducible type aliases using their elaborated environment declarations.
Arguments are substituted into the definition before recursion.
-/
private partial def unfoldTypeAliases
    (env : Environment) : Nat → Expr → Expr
  | 0, typ => typ
  | fuel + 1, typ =>
      let (head, args) := typ.getAppFnArgs
      match env.find? head with
      | some (.defnInfo info) =>
          let unfolded := args.foldl
            (fun fn arg =>
              match fn with
              | .lam _ _ body _ => body.instantiate1 arg
              | _ => .app fn arg)
            info.value
          if unfolded == typ then typ
          else unfoldTypeAliases env fuel unfolded
      | _ => typ

private def schemaIsString : List (String × Json) → Bool
  | [("type", Json.str "STRING")] => true
  | _ => false

/--
Recursively derive Google function parameter schemas from elaborated Lean
types. No source-text parsing or parallel field-type registry is used.
-/
private partial def schemaTypePairsAux
    (fuel : Nat) (originalType : Expr) :
    CoreM (List (String × Json)) := do

  if fuel == 0 then
    return [("type", Json.str "STRING")]

  let env ← getEnv
  let typ := stripOptional originalType
  let typ := unfoldTypeAliases env 12 typ
  let typ := stripOptional typ

  match typ with
  | .app (.const ``List _) element =>
      let items ← schemaTypePairsAux (fuel - 1) element
      return [
        ("type", Json.str "ARRAY"),
        ("items", Json.mkObj items)
      ]

  | .app (.const ``Array _) element =>
      let items ← schemaTypePairsAux (fuel - 1) element
      return [
        ("type", Json.str "ARRAY"),
        ("items", Json.mkObj items)
      ]

  -- A subtype carries a value and a proof of a predicate.
  | .app (.app (.const ``Subtype _) base) _ =>
      return ← schemaTypePairsAux (fuel - 1) base

  | .app (.app (.const ``Sum _) left) right =>
      let leftSchema ← schemaTypePairsAux (fuel - 1) left
      let rightSchema ← schemaTypePairsAux (fuel - 1) right

      -- Sum ExecLang String is an open language name, not a finite enum.
      if schemaIsString leftSchema || schemaIsString rightSchema then
        return [("type", Json.str "STRING")]
      else
        return [
          ("anyOf", Json.arr #[
            Json.mkObj leftSchema,
            Json.mkObj rightSchema
          ])
        ]

  | .const name _ =>
      if name == ``String || name == ``Char ||
         name == ``System.FilePath || name == ``Name then
        return [("type", Json.str "STRING")]

      if name == ``Nat || name == ``Int ||
         name == ``UInt8 || name == ``UInt16 ||
         name == ``UInt32 || name == ``UInt64 ||
         name == ``USize || name == ``Int8 ||
         name == ``Int16 || name == ``Int32 ||
         name == ``Int64 || name == ``ISize then
        return [("type", Json.str "INTEGER")]

      if name == ``Float then
        return [("type", Json.str "NUMBER")]

      if name == ``Bool then
        return [("type", Json.str "BOOLEAN")]

      if name == ``Lean.Json then
        return [("type", Json.str "OBJECT")]

      -- Reflect actual structure fields, omitting proof fields.
      if (getStructureInfo? env name).isSome then
        match env.find? name with
        | some (.inductInfo inductInfo) =>
            match inductInfo.ctors with
            | [ctorName] =>
                let ctor ← getConstInfoCtor ctorName
                let fields :=
                  ((collectFields ctor.type).toList.drop ctor.numParams)
                    |>.take ctor.numFields

                let dataFields := fields.filter fun (_, fieldType) =>
                  !isProofLikeType (unfoldTypeAliases env 8 fieldType)

                -- Transparent wrappers: ValidFilePath, ValidMinutesDuration,
                -- NonEmptyString, System.FilePath, and similar types.
                match dataFields with
                | [(_, innerType)] =>
                    return ← schemaTypePairsAux (fuel - 1) innerType

                -- Multi-field structures become nested OBJECT schemas.
                | _ =>
                    let mut properties : List (String × Json) := []
                    let mut required : Array Json := #[]

                    for (fieldName, fieldType) in dataFields do
                      let key := snakeCase (lastName fieldName)
                      let fieldSchema ←
                        schemaTypePairsAux (fuel - 1) fieldType

                      properties := properties ++ [
                        (key, Json.mkObj fieldSchema)
                      ]

                      if !isOptionalParam fieldType then
                        required := required.push (Json.str key)

                    return [
                      ("type", Json.str "OBJECT"),
                      ("properties", Json.mkObj properties),
                      ("required", Json.arr required)
                    ]
            | _ =>
                return [("type", Json.str "STRING")]
        | _ =>
            return [("type", Json.str "STRING")]

      -- Nullary inductives are reflected as enums.
      match env.find? name with
      | some (.inductInfo inductInfo) =>
          let isEnum :=
            inductInfo.numParams == 0 &&
            inductInfo.numIndices == 0 &&
            !inductInfo.ctors.isEmpty &&
            inductInfo.ctors.all fun ctorName =>
              match env.find? ctorName with
              | some (.ctorInfo ctor) => ctor.numFields == 0
              | _ => false

          if isEnum then
            let values := inductInfo.ctors.toArray.map fun ctorName =>
              Json.str (lastName ctorName)
            return [
              ("type", Json.str "STRING"),
              ("enum", Json.arr values)
            ]
          else
            return [("type", Json.str "STRING")]
      | _ =>
          return [("type", Json.str "STRING")]

  | _ =>
      return [("type", Json.str "STRING")]

schemaTypePairs (typ : Expr) :
    CoreM (List (String × Json)) :=
  schemaTypePairsAux 16 typ

end GenerateGoogleAiFunctions
