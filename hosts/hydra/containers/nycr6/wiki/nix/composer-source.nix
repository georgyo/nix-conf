# The minimal tree Composer needs to resolve and install dependencies:
# core's composer.json, our composer.local.json and composer.lock, and every
# composer.json that composer.local.json's merge-plugin section includes
# (see composer-inputs.nix).
#
# Keeping this small means the fixed-output derivation in composer-deps.nix
# only depends on Composer metadata, not on PHP sources.
{
  lib,
  runCommand,
  composerInputs,
}:
runCommand "nycr-wiki-composer-source" { } ''
  mkdir -p $out
  cp ${../composer/composer.local.json} $out/composer.local.json
  cp ${../composer/composer.lock} $out/composer.lock
  ${lib.concatStrings (
    lib.mapAttrsToList (p: src: ''
      if [ ! -f "${src}" ]; then
        echo "composer.local.json includes ${p}, which does not exist" >&2
        exit 1
      fi
      install -Dm644 "${src}" "$out/${p}"
    '') composerInputs.files
  )}
''
