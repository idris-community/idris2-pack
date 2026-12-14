module Pack.Config.TOML

import Data.List1
import Data.String

import Language.Reflection

import Pack.Config.Types
import Pack.Core
import Pack.Database

import Text.TOML

%default total

export
FromTOML Autoload where
  fromTOML dir v = case v of
    TStr "none"      => Right NoPkgs
    TStr "installed" => Right Installed
    TStr "autolibs"  => Right AutoLibs
    _                => AutoPkgs <$> fromTOML dir v

export
FromTOML Codegen where
  fromTOML = tmap Types.fromString

extractString : (errMsg : String) -> (v : TomlValue) -> Either TOMLErr String
extractString _ (TStr s) = Right s
extractString errMsg _ = Left $ WrongType [] errMsg

export
FromTOML RlwrapConfig where
  fromTOML _ (TBool x)  = Right $ if x then UseRlwrap [] else DoNotUseRlwrap
  fromTOML _ (TStr str) = Right $ UseRlwrap [NoEscape str]
  fromTOML _ (TArr xs)  =
    map (UseRlwrap . fromStrList) $
      traverse (extractString "array of strings") xs
  fromTOML _ _ = Left $ WrongType [] "boolean, string or array of strings"

export
FromTOML CmdArgList where
  fromTOML _ (TStr str) = Right $ [NoEscape str]
  fromTOML _ (TArr xs)  =
    fromStrList <$>
      traverse (extractString "array of strings") xs
  fromTOML _ _ = Left $ WrongType [] "string or array of strings"

export
FromTOML UserConfig where
  fromTOML f v =
      [| MkConfig
          (maybeValAt "collection" f v)
          (maybeValAt "idris2.url" f v)
          (maybeValAt "idris2.commit" f v)
          (toList <$> maybeValAt "idris2.commit" f v)
          (maybeValAt "pack.url" f v)
          (maybeValAt "pack.commit" f v)
          (maybeValAt "idris2.scheme" f v)
          (maybeValAt "idris2.bootstrap" f v)
          (maybeValAt "idris2.bootstrap-stage3" f v)
          (maybeValAt "install.safety-prompt" f v)
          (maybeValAt "install.gc-prompt" f v)
          (maybeValAt "install.gc-purge" f v)
          (maybeValAt "install.warn-depends" f v)
          (maybeValAt "admin.skip-tests" f v)
          (maybeValAt "install.whitelist" f v)
          (maybeValAt "install.with-src" f v)
          (maybeValAt "install.with-docs" f v)
          (maybeValAt "install.use-katla" f v)
          (pure Nothing)
          (maybeValAt "idris2.repl.rlwrap" f v)
          (maybeValAt "idris2.extra-args" f v)
          (maybeValAt "install.libs" f v)
          (maybeValAt "install.apps" f v)
          (maybeValAt "idris2.repl.autoload" f v)
          (maybeValAt "custom" f v)
          (pure Nothing)
          (pure Nothing)
          (maybeValAt "idris2.codegen" f v)
          (pure Nothing)
          (maybeValAt "log" f v)
          (maybeValAt "idris2.git" f v)
      |]

SCHEME_LINE : String
SCHEME_LINE = "scheme=\"chez\""

%macro
initTomlImpl : (scheme : String) -> Elab String
initTomlImpl s =
  maybe "" replaceLine <$> readFile ProjectDir "resources/pack.toml"
  where
    replaceLine : String -> String
    replaceLine = unlines . map (\x => if x == SCHEME_LINE then s else x) . lines

||| Initial content of an auto-generated `PACK_USER_DIR/pack.toml` file.
export %inline
initToml : (scheme : String) -> String
initToml s = initTomlImpl s
