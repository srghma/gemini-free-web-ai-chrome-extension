module

@[expose] public section

structure Codec (m : Type → Type) (rawIn rawOut valIn valOut : Type) where
  decode : rawIn → m valOut
  encode : valIn → rawOut × valOut

abbrev Codec' (m : Type → Type) (raw val : Type) :=
  Codec m raw raw val val

namespace Codec

@[inline] def mk' {m : Type → Type} {rawIn rawOut val : Type}
    (dec : rawIn → m val) (enc : val → rawOut) :
    Codec m rawIn rawOut val val where
  decode := dec
  encode v := (enc v, v)

@[inline] def codec' {m : Type → Type} {raw val : Type}
    (dec : raw → m val) (enc : val → raw) :
    Codec' m raw val :=
  mk' dec enc

@[inline] def encodeRaw {m : Type → Type} {rawIn rawOut valIn valOut : Type}
    (c : Codec m rawIn rawOut valIn valOut) (v : valIn) : rawOut :=
  (c.encode v).1

@[inline] instance {m : Type → Type} {rawIn rawOut valIn : Type} [Functor m] :
    Functor (Codec m rawIn rawOut valIn) where
  map f c :=
    { decode := fun a => f <$> c.decode a
      encode := fun v =>
        let (r, o) := c.encode v
        (r, f o) }

@[inline] instance {m : Type → Type} {rawIn rawOut valIn valOut : Type} [OrElse (m valOut)] :
    OrElse (Codec m rawIn rawOut valIn valOut) where
  orElse c1 c2 :=
    { decode := fun a => c1.decode a <|> (c2 ()).decode a
      encode := c1.encode }

@[inline] instance {m : Type → Type} {rawIn rawOut valIn : Type}
    [Applicative m] [Append rawOut] [EmptyCollection rawOut] :
    Applicative (Codec m rawIn rawOut valIn) where
  pure x :=
    { decode := fun _ => pure x
      encode := fun _ => (∅, x) }
  seq cf cx :=
    { decode := fun a => cf.decode a <*> (cx ()).decode a
      encode := fun v =>
        let (r1, f) := cf.encode v
        let (r2, x) := (cx ()).encode v
        (r1 ++ r2, f x) }

@[inline] def dimap {m : Type → Type} {rawIn rawOut valIn valIn' valOut valOut' : Type} [Functor m]
    (f : valIn' → valIn) (g : valOut → valOut')
    (c : Codec m rawIn rawOut valIn valOut) :
    Codec m rawIn rawOut valIn' valOut' where
  decode a := g <$> c.decode a
  encode v :=
    let (r, o) := c.encode (f v)
    (r, g o)

@[inline] def lcmap {m : Type → Type} {rawIn rawOut valIn valIn' valOut : Type}
    (f : valIn' → valIn)
    (c : Codec m rawIn rawOut valIn valOut) :
    Codec m rawIn rawOut valIn' valOut where
  decode := c.decode
  encode v := c.encode (f v)

@[inline] def hoist {m n : Type → Type} {rawIn rawOut valIn valOut : Type}
    (f : {α : Type} → m α → n α)
    (c : Codec m rawIn rawOut valIn valOut) :
    Codec n rawIn rawOut valIn valOut where
  decode a := f (c.decode a)
  encode := c.encode

@[inline] def identity {m : Type → Type} {a : Type} [Applicative m] : Codec' m a a :=
  codec' pure id

-- Not provided, discouraged
-- partial def fix {m : Type → Type} {raw val : Type} [Inhabited (m val)] [Inhabited raw] (f : Codec' m raw val → Codec' m raw val) : Codec' m raw val :=
--   codec'
--     (fun x => (f (fix f)).decode x)
--     (fun x => encodeRaw (f (fix f)) x)

@[inline] def compose {m : Type → Type} {rawIn rawOut midIn midOut outIn outOut : Type} [Bind m]
    (c2 : Codec m midIn midOut outIn outOut)
    (c1 : Codec m rawIn rawOut midOut midIn) :
    Codec m rawIn rawOut outIn outOut where
  decode a := c1.decode a >>= c2.decode
  encode v :=
    let (mid, out) := c2.encode v
    let (raw, _) := c1.encode mid
    (raw, out)

end Codec

infixl:105 " ~ " => Codec.lcmap
infixr:80 " <~< " => Codec.compose
infixr:80 " >~> " => flip Codec.compose

end
