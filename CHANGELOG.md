# Changelog

## December 2026

* Fields `pack.url` and `pack.commit` have been removed from the `pack.toml`. Customization
  of pack itself is handled just like customization of any other package or app via
  fields in `custom.all.pack`.
* The default `pack.toml` was moved to `resources/pack.toml` and is now used both by
  the micropack installer as well as the installation script.
* pack and the pack collection where moved to idris-community and all references to
  the original repositories from stefan-hoeck have been removed.
