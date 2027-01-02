module Text.Smiles.Parser

import Chem.Elem
import Data.Finite
import Derive.Prelude
import Syntax.T1
import Text.ILex
import Text.ILex.State.Derive
import Text.Smiles.Types

%default total
%language ElabReflection

--------------------------------------------------------------------------------
-- Utilities
--------------------------------------------------------------------------------

%inline
drop : List a -> List a
drop (_::t) = t
drop []     = []

%inline
doubleHead : List a -> List a
doubleHead l@(h::_) = h::l
doubleHead []       = []

public export
data SmilesErr : Type where
  RingBondMismatch   : SmilesErr
  UnclosedRing       : SmilesErr
  ManyEntries        : SmilesErr

export
Interpolation SmilesErr where
  interpolate RingBondMismatch = "Ring bonds do not match"
  interpolate UnclosedRing     = "Unclosed ring"
  interpolate ManyEntries      = "More than one molecule"

%runElab derive "SmilesErr" [Eq,Show]

public export
0 SmilesParseErr : Type
SmilesParseErr = ParseError SmilesErr

data DOB : Type where
  No  : DOB
  Dot : DOB
  Bnd : Bond -> DOB

record RingInfo where
  constructor R
  start : Nat
  nr    : RingNr
  atom  : OrgSubset
  bond  : Maybe Bond
  pos   : BytePos

record AtomInfo where
  constructor A
  node  : Nat
  atom  : OrgSubset

record ST where
  constructor S
  cnt    : Nat
  stck   : List AtomInfo
  atoms  : SnocList OrgSubset
  bonds  : List (Nat,Nat,Bond)
  rings  : List RingInfo

empty : ST
empty = S 0 [] [<] [] []

smilesBond : (xa,ya : Bool) -> Bond
smilesBond True True = Arom
smilesBond _    _    = Sngl

ringBond : (b,c : Maybe Bond) -> (x,y : OrgSubset) -> Maybe Bond
ringBond Nothing Nothing   x y = Just $ smilesBond (isArom x) (isArom y)
ringBond Nothing (Just x)  _ _ = Just x
ringBond (Just x) Nothing  _ _ = Just x
ringBond (Just x) (Just y) _ _ = if x == y then Just x else Nothing

lookupRing : RingNr -> List RingInfo -> Maybe RingInfo
lookupRing r []      = Nothing
lookupRing r (x::xs) = case compare r (nr x) of
  LT => Nothing
  EQ => Just x
  GT => lookupRing r xs

insert : RingInfo -> List RingInfo -> List RingInfo
insert r []      = [r]
insert r (x::xs) = if r.nr < x.nr then r::x::xs else x::insert r xs

delete : RingNr -> List RingInfo -> List RingInfo
delete r []      = []
delete r (x::xs) = if r == x.nr then xs else x::delete r xs

ringBondMismatch : Ring -> BytePos -> BBErr SmilesErr
ringBondMismatch r p =
 let bs := BB p $ incLen (length "\{r}") p
  in B (Custom RingBondMismatch) bs

toEdges : {n : _} -> List (Nat,Nat,b) -> List (Edge n b)
toEdges xs = mapMaybe (\(x,y,z) => tryFromNat x y z) xs

toGraph : ST -> Either (BBErr SmilesErr) SmilesMol
toGraph (S _ _ a b [])                  =
  Right $ G _ (mkGraphL (a <>> []) (toEdges b))
toGraph (S _ _ _ _ (R x r _ b p ::_)) =
 let bs := BB p p in Left $ B (Custom UnclosedRing) bs

atomWithBond : Bond -> OrgSubset -> ST -> ST
atomWithBond b a2 (S c (A n _::ss) sa bs rs) =
  let c2  := S c
      bs2 := (n,c2,b) :: bs
      st2 := A c2 a2 :: ss
   in S c2 st2 (sa:<a2) bs2 rs
atomWithBond b a2 st = st

plainAtom : OrgSubset -> ST -> ST
plainAtom a2 (S c (A n a::ss) sa bs rs) =
  let c2  := S c
      bs2 := (n,c2, smilesBond (isArom a) (isArom a2)) :: bs
      st2 := A c2 a2 :: ss
   in S c2 st2 (sa:<a2) bs2 rs
plainAtom a2 st = st

dottedAtom : OrgSubset -> ST -> ST
dottedAtom a1 (S c st sa bs rs) =
  S (S c) (A (S c) a1 :: st) (sa:<a1) bs rs

addRing : BytePos -> Ring -> ST -> Either (BBErr SmilesErr) ST
addRing p (R r mb1) st =
  case st.stck of
    A n1 a1::_ => case lookupRing r st.rings of
      Just (R n2 nr a2 mb2 p) => case ringBond mb1 mb2 a1 a2 of
        Just b  => Right $ {bonds $= ((n1,n2,b)::), rings $= delete r} st
        Nothing => Left (ringBondMismatch (R r mb1) p)
      Nothing => Right $ {rings $= insert (R n1 r a1 mb1 p)} st
    [] => Right st -- impossible

--------------------------------------------------------------------------------
--          Parser
--------------------------------------------------------------------------------

export
record SSTCK (q : Type) where
  constructor SS
  bufSize_    : Nat
  prev_       : ByteString
  cur_        : IBuffer bufSize_
  prevOffset_ : Nat
  curOffset_  : Nat
  from_       : Ref q (LTENat bufSize_)
  till_       : Ref q (LTENat bufSize_)
  positions_  : Ref q (SnocList BytePos)
  st          : Ref q ST
  dob         : Ref q DOB
  error_      : Ref q (Maybe $ BBErr SmilesErr)
  stack_      : Ref q (SnocList SmilesMol)

%runElab derive "SSTCK" [HasBytes, HasBBErr, HasStack]

init : (n : Nat) -> IBuffer n -> F1 q (SSTCK q)
init n buf = T1.do
  rf  <- ref1 (first n)
  rt  <- ref1 (first n)
  ps  <- ref1 [<]
  s   <- ref1 empty
  db  <- ref1 Dot
  er  <- ref1 Nothing
  st  <- ref1 [<]
  pure (SS n empty buf 0 0 rf rt ps s db er st)

%runElab deriveParserState "SSz" "SST"
  [ "Chain", "NewBranch", "SRing", "Closed", "Err", "Atom"
  ]

endGraph : SSTCK q -> F1 q (Maybe (BBErr SmilesErr))
endGraph sk = T1.do
  st    <- replace1 sk.st empty
  write1 sk.dob Dot
  let Right g := toGraph st | Left err => pure (Just err)
  [<] <- replace1 sk.positions_ [<]
    | _:<p => pure $ Just (B (Unclosed "(") (BB p p))
  case g.order of
    0 => pure Nothing
    _ => push1 sk.stack_ g >> pure Nothing

onAtom : OrgSubset -> Step1 q SSz SSTCK
onAtom a = \sk,t =>
 let s # t := read1 sk.st t
  in case read1 sk.dob t of
       No    # t => writeAs sk.st (plainAtom a s) SRing t
       Bnd b # t =>
        let _ # t := write1 sk.dob No t
         in writeAs sk.st (atomWithBond b a s) SRing t
       Dot # t  =>
        let _ # t := write1 sk.dob No t
         in writeAs sk.st (dottedAtom a s) SRing t

onRing : Ring -> Step1 q SSz SSTCK
onRing r = \sk,t =>
  let p # t := startPos t
      s # t := read1 sk.st t
   in case addRing p r s of
        Right s2 => writeAs sk.st s2 SRing t
        Left  x  => failWith x Err t

atom : List (RExp True, Step q SSz SSTCK)
atom = vals interpolate onAtom values

ring : List (RExp True, Step q SSz SSTCK)
ring = vals interpolate onRing values

bond : List (RExp True, Step q SSz SSTCK)
bond = step '.' dot :: vals interpolate wrt values
  where
    %inline wrt   : Bond -> Step1 q SSz SSTCK
    wrt b = \sk,t => writeAs sk.dob (Bnd b) Atom t

    dot : (k : SSTCK q) => F1 q SST
    dot = writeAs k.dob Dot Atom

openClose : List (RExp True, Step q SSz SSTCK)
openClose = [opn '(' op, close ')' cls]
  where
    op,cls : (k : SSTCK q) => F1 q SST
    op = read1 k.st >>= \s => writeAs k.st ({stck $= doubleHead} s) NewBranch
    cls = read1 k.st >>= \s => writeAs k.st ({stck $= drop} s) Closed

space : List (RExp True, Step q SSz SSTCK)
space = [bytes (plus $ oneof [' ', '\t']) (const end), step nl end]
  where
    nl : RExp True
    nl = "\r\n" <|> '\n' <|> '\r'

    end : (sk : SSTCK q) => F1 q SST
    end = T1.do
      Nothing <- endGraph sk | Just x => failWith x Err
      pure Chain

smilesTrans : Lex1 q SSz SSTCK
smilesTrans =
  lex1
    [ E Chain     $ dfa (atom ++ space)
    , E Atom      $ dfa atom
    , E SRing     $ dfa (atom ++ ring ++ bond ++ openClose ++ space)
    , E NewBranch $ dfa (atom ++ bond)
    , E Closed    $ dfa (atom ++ bond ++ openClose ++ space)
    ]

smilesErr : Arr32 SSz (SSTCK q -> F1 q (BBErr SmilesErr))
smilesErr = arr32 SSz (unexpected []) []

smilesEOI :
     SST
  -> SSTCK q
  -> F1 q (Either (BBErr SmilesErr) (List SmilesMol))
smilesEOI st sk =
  case st == Chain || st == SRing || st == Closed of
    False => arrFail SSTCK smilesErr st sk
    True  => endGraph sk >>= \case
      Just x  => pure (Left x)
      Nothing => getList sk.stack_ >>= pure . Right

public export
smiles : P1 q (BBErr SmilesErr) (List SmilesMol)
smiles = P Chain init smilesTrans snocChunk smilesErr smilesEOI

||| Parses a list of smiles codes separated by whitespace
export %inline
parseSmiles : Origin -> String -> Either SmilesParseErr (List SmilesMol)
parseSmiles = parseString smiles

test : String -> IO ()
test s =
  case parseSmiles Virtual s of
    Right x => for_ x $ \(G _ g) => putStrLn (pretty interpolate interpolate g)
    Left x  => putStrLn "\{x}"

export
readSmilesFrom : Origin -> String -> Either SmilesParseErr SmilesMol
readSmilesFrom o s =
  case parseSmiles o s of
    Left  x   => Left x
    Right []  => Right (G 0 empty)
    Right [g] => Right g
    Right _   => Left (toParseError o s (B (Custom ManyEntries) NoBounds))

export %inline
readSmiles : String -> Either SmilesParseErr SmilesMol
readSmiles = readSmilesFrom Virtual
