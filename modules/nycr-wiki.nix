# The MediaWiki tree for wiki.nycresistor.com, built by the subflake in
# hosts/hydra/containers/nycr6/wiki (see its README.md).
#
# Exposes `packages.nycr-mediawiki` (the w/ tree) and `packages.nycr-mediawiki-php`,
# and one check, `nycr-wiki`, which builds the tree and runs the subflake's
# checks against the revisions locked in *this* flake.lock. Among them:
#   composer-lock-fresh  the composer.json files of the locked sources match
#                        what composer/composer.lock was resolved against
#   flake-lock-in-sync   this flake.lock pins the same MediaWiki revisions as
#                        the subflake's own flake.lock
# so a root `nix flake lock`/`update` that leaves the wiki inconsistent turns
# CI red instead of shipping a mismatched vendor/.
#
# Nothing here is used by hydra yet; nycr6 still serves the hand-managed tree.
{ inputs, lib, ... }:
{
  flake-file.inputs.nycr-wiki = {
    url = "./hosts/hydra/containers/nycr6/wiki";
    inputs.nixpkgs.follows = "nixpkgs";
  };

  perSystem =
    { system, pkgs, ... }:
    let
      wiki = inputs.nycr-wiki;
    in
    {
      packages = {
        nycr-mediawiki = wiki.packages.${system}.mediawiki;
        nycr-mediawiki-php = wiki.packages.${system}.php;
      };

      checks.nycr-wiki = pkgs.linkFarm "nycr-wiki-checks" (
        lib.mapAttrsToList (name: path: { inherit name path; }) wiki.checks.${system}
      );
    };
}
