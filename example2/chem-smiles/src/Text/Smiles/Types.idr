||| A simplified SMILES data type with no support for
||| bracket atoms.
module Text.Smiles.Types

import Chem.Elem
import Data.Refined.Bits8
import Data.String
import Derive.Finite
import Derive.Prelude
import Derive.Refined
import public Data.Graph.Indexed

%default total
%language ElabReflection

--------------------------------------------------------------------------------
--          Atoms
--------------------------------------------------------------------------------

public export
data SubsetAromatic = BArom | CArom | NArom | OArom | SArom | PArom

%runElab derive "SubsetAromatic" [Show,Eq,Ord,Finite]

public export
data OrgSubset = B | C | N | O | F | P | S | Cl | Br | I | OA SubsetAromatic

%runElab derive "OrgSubset" [Show,Eq,Ord,Finite]

export
isArom : OrgSubset -> Bool
isArom (OA _) = True
isArom _      = False

export
Interpolation SubsetAromatic where
  interpolate BArom = "b"
  interpolate CArom = "c"
  interpolate NArom = "n"
  interpolate OArom = "o"
  interpolate SArom = "s"
  interpolate PArom = "p"

export
Interpolation OrgSubset where
  interpolate (OA x) = interpolate x
  interpolate x      = show x

--------------------------------------------------------------------------------
--          Bonds
--------------------------------------------------------------------------------

public export
record RingNr where
  constructor MkRingNr
  value : Bits8
  {auto 0 prf : value < 100}

%runElab derive "RingNr" [Show,Eq,Ord,RefinedInteger]

export
Interpolation RingNr where
  interpolate (MkRingNr x) =
    case x < 10 of
      True  => show x
      False => "%" ++ show x

export
Finite RingNr where
  values = mapMaybe refineRingNr [0..99]

public export
data Bond = Sngl | Arom | Dbl | Trpl | Quad

%runElab derive "Bond" [Show,Eq,Ord,Finite]

export
Interpolation Bond where
  interpolate Sngl = "-"
  interpolate Arom = ":"
  interpolate Dbl  = "="
  interpolate Trpl = "#"
  interpolate Quad = "$"

public export
record Ring where
  constructor R
  ring   : RingNr
  bond   : Maybe Bond

%runElab derive "Ring" [Show,Eq,Finite]

export
Interpolation Ring where
  interpolate (R r (Just b)) = "\{b}\{r}"
  interpolate (R r Nothing)  = "\{r}"

public export
SmilesMol : Type
SmilesMol = Graph Bond OrgSubset
