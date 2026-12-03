# The minimal tree Composer needs to resolve and install dependencies:
# core's composer.json, our composer.local.json and composer.lock, and every
# composer.json that composer.local.json's merge-plugin section includes.
#
# Keeping this small means the fixed-output derivation in composer-deps.nix
# only depends on Composer metadata, not on PHP sources.
{
  lib,
  runCommand,
  jq,
  core,
  extraExtensions,
  extraSkins,
}:
let
  localJson = lib.importJSON ../composer/composer.local.json;
  includes = localJson.extra.merge-plugin.include or [ ];
  # Map an include path like "extensions/Foo/composer.json" to its source.
  sourceFor =
    path:
    let
      parts = lib.splitString "/" path;
      kind = builtins.elemAt parts 0;
      name = builtins.elemAt parts 1;
      rest = lib.concatStringsSep "/" (lib.drop 2 parts);
      extra = if kind == "extensions" then extraExtensions else if kind == "skins" then extraSkins else { };
    in
    if extra ? ${name} then "${extra.${name}}/${rest}" else "${core}/${path}";
in
runCommand "nycr-wiki-composer-source" { nativeBuildInputs = [ jq ]; } ''
  mkdir -p $out
  cp ${core}/composer.json $out/composer.json
  cp ${../composer/composer.local.json} $out/composer.local.json
  cp ${../composer/composer.lock} $out/composer.lock
  ${lib.concatMapStrings (p: ''
    if [ ! -f "${sourceFor p}" ]; then
      echo "composer.local.json includes ${p}, which does not exist" >&2
      exit 1
    fi
    install -Dm644 "${sourceFor p}" "$out/${p}"
  '') includes}
''
