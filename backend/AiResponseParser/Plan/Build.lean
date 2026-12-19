module

public import AiResponseParser.Plan.Types

@[expose] public section

namespace AiResponseParser

def Plan.ofParseResult (res : ParseResult) : Plan :=
  res.filterMap fun
    | .error err => some (.error err)
    | .ok (.command cmd) => some (.ok (.command cmd))
    | .ok (.toolCalls cmds) => some (.ok (.toolCalls cmds))
    | .ok _ => none

def Plan.commands (plan : Plan) : Array ToolCommand :=
  plan.foldl (fun acc item =>
    match item with
    | .error _ => acc
    | .ok (.command cmd) => acc.push (.core cmd)
    | .ok (.toolCalls cmds) =>
      cmds.toList.foldl (fun acc2 entry =>
        match entry with
        | .ok tc => acc2.push tc
        | .error _ => acc2) acc) #[]

end AiResponseParser
