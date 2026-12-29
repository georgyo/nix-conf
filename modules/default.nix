{ inputs, ... }:
{
  flake = with inputs; {
    # Default module, for use in dependent flakes (also exposed as nixosModules.default).
    nixosModule =
      {
        config,
        pkgs,
        lib,
        ...
      }:
      {
        options = { };
        config = {
          environment.systemPackages = [
            agenix.packages.x86_64-linux.default
            pkgs.ghostty.terminfo
          ];
          #nix.package = pkgs.lixPackageSets.lix_2_95.lix;
          #nix.settings.pasta-path = pkgs.passt + /bin/pasta;
          nix.settings.extra-experimental-features = [
            "nix-command"
            "flakes"
            "cgroups"
            "ca-derivations"
          ];
          nix.settings.use-cgroups = true;

          nix.registry = {
            nixpkgs.to = {
              type = "path";
              path = pkgs.path;
            };
          };
        };
      };

    # Same idea as nixosModule but a list or attrset of them.
    nixosModules = {
      default = self.nixosModule;
    };

  };
  systems = [ "x86_64-linux" ];
  perSystem =
    { config, pkgs, ... }:
    {
      formatter = pkgs.nixfmt-tree;
    };
}
