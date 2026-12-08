{ self, lib, ... }:
{
  perSystem =
    {
      system,
      config,
      pkgs,
      ...
    }:
    {
      checks =
        lib.mapAttrs' (name: cfg: lib.nameValuePair "nixos-${name}" cfg.config.system.build.toplevel) (
          lib.filterAttrs (_: cfg: cfg.pkgs.stdenv.hostPlatform.system == system) {
            inherit (self.nixosConfigurations) hydra bnas;
          }
        )
        // {
          inherit (config.packages) flake-inputs;

          # Fails when any .nix file is not formatted the way `nix fmt` leaves it.
          formatting = pkgs.runCommand "check-formatting" { nativeBuildInputs = [ pkgs.nixfmt ]; } ''
            find ${self} -name '*.nix' -exec nixfmt --check {} +
            touch $out
          '';
        };
    };
}
