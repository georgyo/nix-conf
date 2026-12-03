# The composer.json files that Composer reads when it resolves composer.lock:
# core's composer.json plus every file that composer.local.json's
# merge-plugin section includes, mapped to their location in the sources.
#
# Returns
#   files        { "<path in the tree>" = "<store path of the source file>"; }
#   fingerprint  "sha256  path" lines for those files, as committed in
#                composer/sources.sha256 by `nix run .#update`
#   stale        paths whose content differs from composer/sources.sha256
#
# composer.lock is only valid for the composer.json contents it was resolved
# against. Flake inputs can move without composer.lock being regenerated
# (for example when a parent flake re-locks this one), so the tree refuses to
# build when `stale` is not empty.
{
  lib,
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
      extra =
        if kind == "extensions" then
          extraExtensions
        else if kind == "skins" then
          extraSkins
        else
          { };
    in
    if extra ? ${name} then "${extra.${name}}/${rest}" else "${core}/${path}";

  files = {
    "composer.json" = "${core}/composer.json";
  }
  // lib.genAttrs includes sourceFor;

  hashOf = src: if builtins.pathExists src then builtins.hashFile "sha256" src else "missing";

  current = lib.mapAttrs (_: hashOf) files;

  committedFile = ../composer/sources.sha256;
  committed =
    if builtins.pathExists committedFile then
      lib.listToAttrs (
        map
          (
            line:
            let
              m = builtins.match "([0-9a-f]+|missing)  (.+)" line;
            in
            lib.nameValuePair (builtins.elemAt m 1) (builtins.elemAt m 0)
          )
          (
            lib.filter (l: l != "" && !(lib.hasPrefix "#" l)) (
              lib.splitString "\n" (builtins.readFile committedFile)
            )
          )
      )
    else
      { };
in
{
  inherit files;

  fingerprint = lib.concatStrings (lib.mapAttrsToList (path: hash: "${hash}  ${path}\n") current);

  stale = lib.filter (p: (current.${p} or null) != (committed.${p} or null)) (
    lib.unique (lib.attrNames current ++ lib.attrNames committed)
  );
}
