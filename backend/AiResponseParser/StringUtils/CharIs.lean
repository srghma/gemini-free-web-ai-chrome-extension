module

@[expose] public section

-- ==== FILE: backend/AiResponseParser/StringUtils/CharIs.lean ====
namespace AiResponseParser

@[inline, implicit_reducible] def isSpaceOrTab (c : Char) : Bool :=
  c matches ' ' | '\t'

@[inline, implicit_reducible] def isWordChar (c : Char) : Bool :=
  c.isAlphanum || c == '_'

@[inline, implicit_reducible] def isIdentStart (c : Char) : Bool :=
  c.isAlpha || c == '_'

@[inline, implicit_reducible] def isIdentCont (c : Char) : Bool :=
  c.isAlphanum || c == '_'

@[inline, implicit_reducible] def isUpperOrDigitOrUnderscore (c : Char) : Bool :=
  c.isUpper || c.isDigit || c == '_'

end AiResponseParser
