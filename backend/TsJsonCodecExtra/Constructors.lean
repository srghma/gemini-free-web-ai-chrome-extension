module

public import Lean.Parser.Term
public import Lean.Parser.Do
public import TsJsonCodecExtra.Codec

@[expose] public section

namespace TsJsonCodecExtra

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

syntax "tsObjCodec" str term "=>" "{" term,+ "}" : term

macro_rules
  | `(tsObjCodec $name:str $ctor:term => { $ps,* }) => do
    let psArr := ps.getElems
    let mut xs : Array Ident := #[]
    let mut rs : Array Ident := #[]
    let mut os : Array Ident := #[]
    let mut fs : Array Ident := #[]
    for i in [0:psArr.size] do
      xs := xs.push (mkIdent (Name.mkSimple s!"_x{i}"))
      rs := rs.push (mkIdent (Name.mkSimple s!"_r{i}"))
      os := os.push (mkIdent (Name.mkSimple s!"_o{i}"))
      fs := fs.push (mkIdent (Name.mkSimple s!"_f{i}"))
    let mut decStmts : Array (TSyntax `Lean.Parser.Term.doSeqItem) := #[]
    for (x, p) in xs.zip psArr do
      decStmts := decStmts.push (← `(doSeqItem| let $x:ident ← ($p).prop.decode _obj))
    let ctorApp ← mkCtorApp ctor xs
    decStmts := decStmts.push (← `(doSeqItem| return $ctorApp:term))

    let mut encStmts : Array (TSyntax `Lean.Parser.Term.doSeqItem) := #[]
    for ((r, o), (p, x)) in (rs.zip os).zip (psArr.zip xs) do
      encStmts := encStmts.push (← `(doSeqItem| let ($r:ident, $o:ident) := ($p).prop.encode $x))
    let pairsExpr ← mkAppendExpr rs
    let ctorApp ← mkCtorApp ctor os
    encStmts := encStmts.push (← `(doSeqItem|
      return (Lean.Json.mkObj $pairsExpr, $ctorApp:term)))

    let mut fieldExprs : Array (TSyntax `term) := #[]
    for (f, p) in fs.zip psArr do
      let _ := f
      fieldExprs := fieldExprs.push (← `(term| ($p).fields))
    let fieldsList ← match fieldExprs.toList with
      | [] => `([])
      | first :: rest => rest.foldlM (fun acc t => `(term| $acc:term ++ $t:term)) first

    let pat ← match xs.toList.reverse with
      | [] => `(term| ())
      | last :: revRest =>
          let lastTerm : TSyntax `term := ⟨last.raw⟩
          let revRestTerms := revRest.map fun x => (⟨x.raw⟩ : TSyntax `term)
          revRestTerms.foldlM (fun acc x => `(term| ($x:term, $acc:term))) lastTerm

    `({ codec :=
          { decode := fun j => JsonCodec.mapDecodeErr (.named $name) do
              let _obj ← JsonCodec.jobject.decode j
              $[$decStmts]*
            encode := fun $pat => Id.run do
              $[$encStmts]* }
        ts := TsJsonCodecExtra.TsType.object $fieldsList })

declare_syntax_cat tsEnumArm
syntax (name := tsEnumArmRule) "|" "." ident "=>" str : tsEnumArm
syntax "tsEnumCodec" term tsEnumArm* : term

macro_rules
  | `(tsEnumCodec $ty:term $arms:tsEnumArm*) => do
    let mut parseAlts : Array (TSyntax ``Lean.Parser.Term.matchAltExpr) := #[]
    let mut printAlts : Array (TSyntax ``Lean.Parser.Term.matchAltExpr) := #[]
    let mut litExprs : Array (TSyntax `term) := #[]
    for arm in arms do
      let raw := arm.raw
      let ctor : Ident := ⟨raw[2]⟩
      let strLit : TSyntax `str := ⟨raw[4]⟩
      parseAlts := parseAlts.push (← `(Lean.Parser.Term.matchAltExpr|
        | $strLit => some .$ctor))
      printAlts := printAlts.push (← `(Lean.Parser.Term.matchAltExpr|
        | .$ctor => $strLit))
      litExprs := litExprs.push (← `(term| $strLit))
    let litList ← `([$litExprs,*])
    `(TsJsonCodecExtra.enumSum
        (α := $ty)
        (fun s => match s with
          $parseAlts:matchAlt*
          | _ => none)
        (fun v => match v with
          $printAlts:matchAlt*)
        $litList)

declare_syntax_cat tsSumArm
syntax (name := tsSumArmNullary) "|" "." ident : tsSumArm
syntax (name := tsSumArmRecord)  "|" "." ident "=>" "{" term,+ "}" : tsSumArm
syntax (name := tsSumArmTerm)    "|" "." ident "=>" term : tsSumArm
syntax "tsSumCodec" str term tsSumArm* : term

macro_rules
  | `(tsSumCodec $name:str $ty:term $arms:tsSumArm*) => do
    let mut decAlts : Array (TSyntax ``Lean.Parser.Term.matchAltExpr) := #[]
    let mut encAlts : Array (TSyntax ``Lean.Parser.Term.matchAltExpr) := #[]
    let mut tsMembers : Array (TSyntax `term) := #[]
    for armWithChoice in arms do
      let armRaw :=
        if armWithChoice.raw.getKind == `choice then
          let args := armWithChoice.raw.getArgs
          (args.find? (fun stx => stx.getKind == ``tsSumArmRecord)).getD (armWithChoice.raw.getArg 0)
        else armWithChoice.raw
      let kind := armRaw.getKind
      if kind == ``tsSumArmNullary then
        let ctor : Ident := ⟨armRaw[2]⟩
        let tagLit := Syntax.mkStrLit ctor.getId.eraseMacroScopes.toString
        decAlts := decAlts.push (← `(Lean.Parser.Term.matchAltExpr|
          | $tagLit => .ok .$ctor))
        encAlts := encAlts.push (← `(Lean.Parser.Term.matchAltExpr|
          | .$ctor => Lean.Json.mkObj [("tag", .str $tagLit)]))
        tsMembers := tsMembers.push (← `(term|
          TsJsonCodecExtra.TsType.object [
            { name := "tag", type := TsJsonCodecExtra.TsType.literal $tagLit }
          ]))
      else if kind == ``tsSumArmRecord then
        let ctor : Ident := ⟨armRaw[2]⟩
        let tagLit := Syntax.mkStrLit ctor.getId.eraseMacroScopes.toString
        let psArr : Array (TSyntax `term) := armRaw[5].getSepArgs.map (⟨·⟩)
        let mut xs : Array Ident := #[]
        let mut rs : Array Ident := #[]
        let mut fieldExprs : Array (TSyntax `term) := #[]
        for i in [0:psArr.size] do
          xs := xs.push (mkIdent (Name.mkSimple s!"_x{i}"))
          rs := rs.push (mkIdent (Name.mkSimple s!"_r{i}"))
        let mut decStmts : Array (TSyntax `Lean.Parser.Term.doSeqItem) := #[]
        for (x, p) in xs.zip psArr do
          decStmts := decStmts.push (← `(doSeqItem| let $x:ident ← ($p).prop.decode _vObj))
          fieldExprs := fieldExprs.push (← `(term| ($p).fields))
        let ctorBase ← `(term| .$ctor:ident)
        let ctorApp ← mkCtorApp ctorBase xs
        decStmts := decStmts.push (← `(doSeqItem| return $ctorApp:term))

        let mut encStmts : Array (TSyntax `Lean.Parser.Term.doSeqItem) := #[]
        for (r, (p, x)) in rs.zip (psArr.zip xs) do
          encStmts := encStmts.push (← `(doSeqItem| let ($r:ident, _) := ($p).prop.encode $x))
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
        let vFields ← match fieldExprs.toList with
          | [] => `([])
          | first :: rest => rest.foldlM (fun acc t => `(term| $acc:term ++ $t:term)) first
        tsMembers := tsMembers.push (← `(term|
          TsJsonCodecExtra.TsType.object [
            { name := "tag", type := TsJsonCodecExtra.TsType.literal $tagLit },
            { name := "value", type := TsJsonCodecExtra.TsType.object $vFields }
          ]))
      else if kind == ``tsSumArmTerm then
        let ctor : Ident := ⟨armRaw[2]⟩
        let codec : TSyntax `term := ⟨armRaw[4]⟩
        let tagLit := Syntax.mkStrLit ctor.getId.eraseMacroScopes.toString
        decAlts := decAlts.push (← `(Lean.Parser.Term.matchAltExpr|
          | $tagLit => do
            let _val ← (JsonCodec.prop "value" JsonCodec.json).decode _obj
            JsonCodec.mapDecodeErr (.atKey "value") do
              let _x ← ($codec).codec.decode _val
              return .$ctor _x))
        encAlts := encAlts.push (← `(Lean.Parser.Term.matchAltExpr|
          | .$ctor _x =>
            Lean.Json.mkObj [("tag", .str $tagLit), ("value", Codec.encodeRaw ($codec).codec _x)]))
        tsMembers := tsMembers.push (← `(term|
          TsJsonCodecExtra.TsType.object [
            { name := "tag", type := TsJsonCodecExtra.TsType.literal $tagLit },
            { name := "value", type := ($codec).ts }
          ]))
      else
        Macro.throwUnsupported

    let tsMembersList ← `([$tsMembers,*])
    `({ codec := Codec.codec'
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
            $encAlts:matchAlt*)
        ts := TsJsonCodecExtra.TsType.union $tsMembersList })

declare_syntax_cat tsTaggedEventArm
syntax (name := tsTaggedEventArmRule) "|" "." ident str "=>" term : tsTaggedEventArm
syntax "tsTaggedEventCodec" str str term tsTaggedEventArm* : term

macro_rules
  | `(tsTaggedEventCodec $name:str $tagKey:str $ty:term $arms:tsTaggedEventArm*) => do
    let mut casesExprs : Array (TSyntax `term) := #[]
    let mut tagAlts : Array (TSyntax ``Lean.Parser.Term.matchAltExpr) := #[]
    let mut decAlts : Array (TSyntax ``Lean.Parser.Term.matchAltExpr) := #[]
    let mut encAlts : Array (TSyntax ``Lean.Parser.Term.matchAltExpr) := #[]
    for arm in arms do
      let raw := arm.raw
      let ctor : Ident := ⟨raw[2]⟩
      let tagStr : TSyntax `str := ⟨raw[3]⟩
      let subCodec : TSyntax `term := ⟨raw[5]⟩
      casesExprs := casesExprs.push (← `(term| ($subCodec).ts))
      tagAlts := tagAlts.push (← `(Lean.Parser.Term.matchAltExpr| | .$ctor _ => $tagStr))
      decAlts := decAlts.push (← `(Lean.Parser.Term.matchAltExpr|
        | $tagStr => .$ctor <$> ($subCodec).codec.decode j))
      encAlts := encAlts.push (← `(Lean.Parser.Term.matchAltExpr|
        | .$ctor x => Codec.encodeRaw ($subCodec).codec x))
    let _ := tagAlts
    let tsList ← `([$casesExprs,*])
    `({ codec := Codec.codec'
          (fun (j : Lean.Json) =>
            JsonCodec.mapDecodeErr (.named $name)
              (match JsonCodec.jobject.decode j with
                | .error _e => .error _e
                | .ok _obj =>
                  match (JsonCodec.prop $tagKey JsonCodec.string).decode _obj with
                  | .error _e => .error _e
                  | .ok _tag =>
                    match _tag with
                    $decAlts:matchAlt*
                    | _ => .error (.atKey $tagKey (.unexpectedValue (.str _tag)))))
          (fun (v : $ty) =>
            match v with
            $encAlts:matchAlt*)
        ts := TsJsonCodecExtra.TsType.union $tsList })

end TsJsonCodecExtra
