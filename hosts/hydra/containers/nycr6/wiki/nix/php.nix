# The PHP build the tree expects. This mirrors the phpPackage in
# nix-conf/hosts/hydra/containers/nycr6.nix (extensions only; the php.ini
# tuning there is a deployment concern). It is used for Composer at build
# time and by the smoke test. Deployments may use their own PHP as long as it
# is the same major.minor and has these extensions.
{ pkgs }:
pkgs.php.buildEnv {
  extensions =
    { enabled, all }:
    enabled
    ++ (with all; [
      imagick
      apcu
      wikidiff2
      luasandbox
    ])
    # Newer nixpkgs builds opcache into PHP itself (no separate extension).
    ++ pkgs.lib.optional (all ? opcache) all.opcache;
}
