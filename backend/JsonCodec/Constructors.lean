module

public import Lean.Parser.Term
public import Lean.Parser.Do
public import JsonCodec.Basic

@[expose] public section

namespace JsonCodec

open Lean
open Lean.Parser.Term

private def mkCtorApp (base : TSyntax `term) (args : Array Ident) : MacroM (TSyntax `term) := do
  if args.isEmpty then
    return base
  else
    let argTerms : TSyntaxArray `term := args.map fun arg => (⟨arg.raw⟩ : TSyntax `term)
    return Syntax.mkApp base argTerms

private def mkAppendExpr (idents : Array Ident) : MacroM (TSyntax `term) := do
  let terms := idents.map fun ident => (⟨ident.raw⟩ : TSyntax `term)
  match terms.toList with
  | [] => `([])
  | first :: rest => rest.foldlM (fun acc term => `(term| $acc:term ++ $term:term)) first


syntax "objCodec" str term "=>" "{" term,+ "}" : term

macro_rules
  | `(objCodec $name:str $ctor:term => { $ps,* }) => do
    let psArr := ps.getElems
    let mut xs : Array Ident := #[]
    let mut rs : Array Ident := #[]
    let mut os : Array Ident := #[]
    for i in [0:psArr.size] do
      xs := xs.push (mkIdent (Name.mkSimple s!"_x{i}"))
      rs := rs.push (mkIdent (Name.mkSimple s!"_r{i}"))
      os := os.push (mkIdent (Name.mkSimple s!"_o{i}"))
    let mut decStmts : Array (TSyntax `Lean.Parser.Term.doSeqItem) := #[]
    for (x, p) in xs.zip psArr do
      decStmts := decStmts.push (← `(doSeqItem| let $x:ident ← ($p).decode _obj))
    let ctorApp ← mkCtorApp ctor xs
    decStmts := decStmts.push (← `(doSeqItem| return $ctorApp:term))

    let mut encStmts : Array (TSyntax `Lean.Parser.Term.doSeqItem) := #[]
    for ((r, o), (p, x)) in (rs.zip os).zip (psArr.zip xs) do
      encStmts := encStmts.push (← `(doSeqItem| let ($r:ident, $o:ident) := ($p).encode $x))
    let pairsExpr ← mkAppendExpr rs
    let ctorApp ← mkCtorApp ctor os
    encStmts := encStmts.push (← `(doSeqItem|
      return (Lean.Json.mkObj $pairsExpr, $ctorApp:term)))

    let pat ← match xs.toList.reverse with
      | [] => `(term| ())
      | last :: revRest =>
          let lastTerm : TSyntax `term := ⟨last.raw⟩
          let revRestTerms := revRest.map fun x => (⟨x.raw⟩ : TSyntax `term)
          revRestTerms.foldlM (fun acc x => `(term| ($x:term, $acc:term))) lastTerm

    `({ decode := fun j => JsonCodec.mapDecodeErr (.named $name) do
          let _obj ← JsonCodec.jobject.decode j
          $[$decStmts]*
        encode := fun $pat => Id.run do
          $[$encStmts]* })

declare_syntax_cat jsonSumArm
syntax (name := jsonSumArmNullary) "|" "." ident : jsonSumArm
syntax (name := jsonSumArmRecord)  "|" "." ident "=>" "{" term,+ "}" : jsonSumArm
syntax (name := jsonSumArmTerm)    "|" "." ident "=>" term : jsonSumArm

syntax "sumCodec" str term jsonSumArm* : term

macro_rules
  | `(sumCodec $name:str $ty:term $arms:jsonSumArm*) => do
    let mut decAlts : Array (TSyntax ``Lean.Parser.Term.matchAltExpr) := #[]
    let mut encAlts : Array (TSyntax ``Lean.Parser.Term.matchAltExpr) := #[]
    for armWithChoice in arms do
      let armRaw :=
        if armWithChoice.raw.getKind == `choice then
          let args := armWithChoice.raw.getArgs
          (args.find? (fun stx => stx.getKind == ``jsonSumArmRecord)).getD (armWithChoice.raw.getArg 0)
        else armWithChoice.raw
      let kind := armRaw.getKind
      if kind == ``jsonSumArmNullary then
        let ctor : Ident := ⟨armRaw[2]⟩
        let tagLit := Syntax.mkStrLit ctor.getId.eraseMacroScopes.toString
        decAlts := decAlts.push (← `(Lean.Parser.Term.matchAltExpr|
          | $tagLit => .ok .$ctor))
        encAlts := encAlts.push (← `(Lean.Parser.Term.matchAltExpr|
          | .$ctor => Lean.Json.mkObj [("tag", .str $tagLit)]))
      else if kind == ``jsonSumArmRecord then
        let ctor : Ident := ⟨armRaw[2]⟩
        let tagLit := Syntax.mkStrLit ctor.getId.eraseMacroScopes.toString
        let psArr : Array (TSyntax `term) := armRaw[5].getSepArgs.map (⟨·⟩)
        let mut xs : Array Ident := #[]
        let mut rs : Array Ident := #[]
        for i in [0:psArr.size] do
          xs := xs.push (mkIdent (Name.mkSimple s!"_x{i}"))
          rs := rs.push (mkIdent (Name.mkSimple s!"_r{i}"))
        let mut decStmts : Array (TSyntax `Lean.Parser.Term.doSeqItem) := #[]
        for (x, p) in xs.zip psArr do
          decStmts := decStmts.push (← `(doSeqItem| let $x:ident ← ($p).decode _vObj))
        let ctorBase ← `(term| .$ctor:ident)
        let ctorApp ← mkCtorApp ctorBase xs
        decStmts := decStmts.push (← `(doSeqItem| return $ctorApp:term))

        let mut encStmts : Array (TSyntax `Lean.Parser.Term.doSeqItem) := #[]
        for (r, (p, x)) in rs.zip (psArr.zip xs) do
          encStmts := encStmts.push (← `(doSeqItem| let ($r:ident, _) := ($p).encode $x))
        let pairsExpr ← mkAppendExpr rs
        encStmts := encStmts.push (← `(doSeqItem|
          return Lean.Json.mkObj [("tag", .str $tagLit), ("value", Lean.Json.mkObj $pairsExpr)]))

        decAlts := decAlts.push (← `(Lean.Parser.Term.matchAltExpr|
          | $tagLit => do
            let _val ← (JsonCodec.prop "value" JsonCodec.json).decode _obj
            JsonCodec.mapDecodeErr (.atKey "value") (JsonCodec.mapDecodeErr (.named $tagLit) do
              let _vObj ← JsonCodec.jobject.decode _val
              $[$decStmts]*)))
        let ctorBase ← `(term| .$ctor:ident)
        let ctorPat ← mkCtorApp ctorBase xs
        encAlts := encAlts.push (← `(Lean.Parser.Term.matchAltExpr|
          | $ctorPat:term => Id.run do
            $[$encStmts]*))
      else if kind == ``jsonSumArmTerm then
        let ctor : Ident := ⟨armRaw[2]⟩
        let codec : TSyntax `term := ⟨armRaw[4]⟩
        let tagLit := Syntax.mkStrLit ctor.getId.eraseMacroScopes.toString
        decAlts := decAlts.push (← `(Lean.Parser.Term.matchAltExpr|
          | $tagLit => do
            let _val ← (JsonCodec.prop "value" JsonCodec.json).decode _obj
            JsonCodec.mapDecodeErr (.atKey "value") do
              let _x ← ($codec).decode _val
              return .$ctor _x))
        encAlts := encAlts.push (← `(Lean.Parser.Term.matchAltExpr|
          | .$ctor _x =>
            Lean.Json.mkObj [("tag", .str $tagLit), ("value", Codec.encodeRaw ($codec) _x)]))
      else
        Macro.throwUnsupported

    `(Codec.codec'
        (fun (j : Lean.Json) =>
          JsonCodec.mapDecodeErr (.named $name)
            (match JsonCodec.jobject.decode j with
             | .error _e => .error _e
             | .ok _obj =>
               match (JsonCodec.prop "tag" JsonCodec.string).decode _obj with
               | .error _e => .error _e
               | .ok _tag =>
                 match _tag with
                 $decAlts:matchAlt*
                 | _ => .error (.atKey "tag" (.unexpectedValue (.str _tag)))))
        (fun (v : $ty) =>
          match v with
          $encAlts:matchAlt*))

end JsonCodec
