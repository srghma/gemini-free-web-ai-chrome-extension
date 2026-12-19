module

public import Lean.Data.Json

@[expose] public section

namespace TsJsonCodecExtra

mutual
  structure TsField where
    name : String
    type : TsType
    optional : Bool := false
    deriving Repr

  inductive TsType where
    | string
    | number
    | boolean
    | null
    | unknown
    | literal (val : String)
    | array (elem : TsType)
    | nullable (inner : TsType)
    | union (members : List TsType)
    | intersection (members : List TsType)
    | object (fields : List TsField)
    | ref (relFile : String) (tsName : String)
    deriving Repr
end

instance : Inhabited TsType := ⟨.unknown⟩
instance : Inhabited TsField := ⟨{ name := "", type := .unknown }⟩

mutual
  partial def TsField.beq (a b : TsField) : Bool :=
    a.name == b.name && a.optional == b.optional && TsType.beq a.type b.type

  partial def TsType.beq : TsType → TsType → Bool
    | .string, .string => true
    | .number, .number => true
    | .boolean, .boolean => true
    | .null, .null => true
    | .unknown, .unknown => true
    | .literal x, .literal y => x == y
    | .array x, .array y => TsType.beq x y
    | .nullable x, .nullable y => TsType.beq x y
    | .union xs, .union ys =>
      xs.length == ys.length && (xs.zip ys).all (fun (x, y) => TsType.beq x y)
    | .intersection xs, .intersection ys =>
      xs.length == ys.length && (xs.zip ys).all (fun (x, y) => TsType.beq x y)
    | .object xs, .object ys =>
      xs.length == ys.length && (xs.zip ys).all (fun (x, y) => TsField.beq x y)
    | .ref f1 n1, .ref f2 n2 => f1 == f2 && n1 == n2
    | _, _ => false
end

instance : BEq TsField := ⟨TsField.beq⟩
instance : BEq TsType := ⟨TsType.beq⟩

structure TsDecl where
  relFile : String
  tsName : String
  body : TsType
  deriving Repr, BEq, Inhabited

def escapeTsString (s : String) : String :=
  Lean.Json.str s |>.compress

def isSimpleTsIdent (s : String) : Bool :=
  if s.isEmpty then false
  else
    let chars := s.toList
    match chars with
    | [] => false
    | c0 :: rest =>
      (c0.isAlpha || c0 == '_' || c0 == '$') &&
      rest.all (fun c => c.isAlphanum || c == '_' || c == '$')

def renderFieldName (s : String) : String :=
  if isSimpleTsIdent s then s else escapeTsString s

def needsArrayParens : TsType → Bool
  | .union _ => true
  | .intersection _ => true
  | .nullable _ => true
  | _ => false

partial def renderTsType (indent : Nat) : TsType → String
  | .string => "string"
  | .number => "number"
  | .boolean => "boolean"
  | .null => "null"
  | .unknown => "unknown"
  | .literal v => escapeTsString v
  | .array elem =>
    let inner := renderTsType indent elem
    if needsArrayParens elem then s!"({inner})[]" else s!"{inner}[]"
  | .nullable inner =>
    s!"{renderTsType indent inner} | null"
  | .union members =>
    match members with
    | [] => "never"
    | ms => String.intercalate " | " (ms.map (renderTsType indent))
  | .intersection members =>
    match members with
    | [] => "unknown"
    | ms => String.intercalate " & " (ms.map (renderTsType indent))
  | .object fields =>
    if fields.isEmpty then "{}"
    else
      let pad := String.ofList (List.replicate (indent + 2) ' ')
      let closePad := String.ofList (List.replicate indent ' ')
      let lines := fields.map fun f =>
        let q := if f.optional then "?" else ""
        s!"{pad}{renderFieldName f.name}{q}: {renderTsType (indent + 2) f.type};"
      "{\n" ++ String.intercalate "\n" lines ++ s!"\n{closePad}}"
  | .ref _ tsName => tsName

def renderTsDecl (d : TsDecl) : String :=
  match d.body with
  | .object fields =>
    if fields.isEmpty then
      s!"export interface {d.tsName} " ++ "{}"
    else
      let body := renderTsType 0 (.object fields)
      s!"export interface {d.tsName} {body}"
  | other =>
    s!"export type {d.tsName} = {renderTsType 0 other};"

mutual
  partial def collectRefsField (f : TsField) : List (String × String) :=
    collectRefsType f.type

  partial def collectRefsType : TsType → List (String × String)
    | .array e => collectRefsType e
    | .nullable i => collectRefsType i
    | .union ms => ms.flatMap collectRefsType
    | .intersection ms => ms.flatMap collectRefsType
    | .object fs => fs.flatMap collectRefsField
    | .ref rf tn => [(rf, tn)]
    | _ => []
end

def stripTsExt (s : String) : String :=
  if s.endsWith ".ts" then (s.dropEnd 3).toString else s

def dropCommonPrefix : List String → List String → List String × List String
  | a :: as, b :: bs =>
    if a == b then dropCommonPrefix as bs else (a :: as, b :: bs)
  | as, bs => (as, bs)

def relativeImportPath (fromRelFile targetRelFile : String) : String :=
  let fromParts := (fromRelFile.splitOn "/").dropLast
  let toAll := targetRelFile.splitOn "/"
  let toDir := toAll.dropLast
  let toBase := stripTsExt (toAll.getLastD "")
  let (upParts, downDir) := dropCommonPrefix fromParts toDir
  let ups := List.replicate upParts.length ".."
  let joined := ups ++ downDir ++ [toBase]
  if upParts.isEmpty then
    "./" ++ String.intercalate "/" joined
  else
    String.intercalate "/" joined

def groupImports (fromFile : String) (refs : List (String × String)) :
    List (String × List String) := Id.run do
  let filtered := refs.filter (fun (f, _) => f != fromFile)
  let mut byFile : List (String × List String) := []
  for (f, name) in filtered do
    match byFile.find? (fun p => p.1 == f) with
    | some (_, names) =>
      if !names.contains name then
        byFile := byFile.map (fun (k, v) => if k == f then (k, v ++ [name]) else (k, v))
    | none =>
      byFile := byFile ++ [(f, [name])]
  let sortedFiles := byFile.toArray.qsort (fun a b => a.1 < b.1) |>.toList
  return sortedFiles.map fun (f, names) =>
    (relativeImportPath fromFile f, (names.toArray.qsort (· < ·)).toList)

def renderTsFile (relFile : String) (decls : List TsDecl) : String :=
  let header := "// GENERATED BY lake exe generate-ts — DO NOT EDIT\n"
  let refs := decls.flatMap (fun d => collectRefsType d.body)
  let imports := groupImports relFile refs
  let importLines := imports.map fun (modPath, names) =>
    let namesStr := String.intercalate ", " names
    s!"import type \{ {namesStr} } from {escapeTsString modPath};"
  let importBlock :=
    if importLines.isEmpty then ""
    else "\n" ++ String.intercalate "\n" importLines ++ "\n"
  let declBlock := String.intercalate "\n\n" (decls.map renderTsDecl)
  header ++ importBlock ++ "\n" ++ declBlock ++ "\n"

end TsJsonCodecExtra
