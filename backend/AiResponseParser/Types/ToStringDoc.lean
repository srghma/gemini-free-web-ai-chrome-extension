module

-- ==== FILE: backend/AiResponseParser/Types/ToStringDoc.lean ====
public import AiResponseParser.Types.ToFromStringCommon

@[expose] public section

namespace AiResponseParser

structure BlockFormat where
  bullet : String
  pipeIndent : Nat
  deriving Repr, BEq, Inhabited

abbrev indentSpaces (n : Nat) : String :=
  Nat.repeat (·.push ' ') n ""

abbrev topLevelBlockFormat : BlockFormat :=
  { bullet := "-", pipeIndent := defaultPipeIndent }

abbrev toolEntryBlockFormat : BlockFormat :=
  { bullet := "  *", pipeIndent := toolPipeIndent }

def indentPipeBlock (pipeIndent : Nat) (text : String.Slice) : String :=
  if text.isEmpty then ""
  else
    let pad := indentSpaces pipeIndent
    let (_, out) := Id.run <| forIn (splitLinesPreserveEmpty text) (true, "") fun line (first, acc) => do
      let acc' := ((if first then acc else acc.push '\n') ++ pad).push '|'
      let acc'' := if line.isEmpty then acc' else (acc'.push ' ') ++ line.copy
      return .yield (false, acc'')
    out

def appendPipeBody (pipeIndent : Nat) (hdr : String) (body : String.Slice) : String :=
  if body.isEmpty then hdr else hdr ++ "\n" ++ indentPipeBlock pipeIndent body

end AiResponseParser
