module

public meta import Lean.Data.Json.Printer
public meta import LenientJsonParser.Core
public meta import LenientJsonParser.Spans

@[expose] public section

namespace LenientJsonParser.Tests

open Lean

-- Surrogate pair + scientific notation + trailing comma
#guard (parseJsonLenient "{\"a\":\"\\uD83D\\uDE00\",\"b\":1.25e2,}").map Json.compress ==
  some "{\"a\":\"😀\",\"b\":125}"

-- Top-level comma-separated objects
#guard (parseJsonLenient "{\"x\":1}, {\"y\":2}").map Json.compress ==
  some "[{\"x\":1},{\"y\":2}]"

-- Missing outer '}' inside array (Qwen malformed)
#guard (parseJsonLenient "[{\"name\":\"bash\",\"arguments\":{\"command\":\"echo 1\"},{\"name\":\"bash\",\"arguments\":{\"command\":\"echo 2\"}").map Json.compress ==
  some "[{\"arguments\":{\"command\":\"echo 1\"},\"name\":\"bash\"},{\"arguments\":{\"command\":\"echo 2\"},\"name\":\"bash\"}]"

-- Truncated array / trailing comma
#guard (parseJsonLenient "[{\"name\":\"bash\",\"arguments\":{\"command\":\"echo ok\"},").map Json.compress ==
  some "[{\"arguments\":{\"command\":\"echo ok\"},\"name\":\"bash\"}]"

-- Unescaped newline inside string + duplicate key (last wins)
#guard (parseJsonLenient "{\"k\":1,\"k\":2,\"s\":\"line1\nline2\"}").map Json.compress ==
  some "{\"k\":2,\"s\":\"line1\\nline2\"}"

-- Strict JSON parser fast-path equivalence
#guard (parseJsonSafe "{\"a\":[1,true,false,null,-3.5]}").map Json.compress ==
  some "{\"a\":[1,true,false,null,-3.5]}"

-- Span extraction ignoring brackets inside quotes
#guard jsonBlocks "Here is text {\"a\": [1, 2], \"b\": \"}\"} and trailing [10, 20]" ==
  ["{\"a\": [1, 2], \"b\": \"}\"}", "[10, 20]"]

end LenientJsonParser.Tests
