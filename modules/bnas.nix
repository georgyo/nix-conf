{ inputs, self, ... }:
let
  inherit (inputs.self.lib.mk-os) linux;
in
{
  flake.modules.nixos.bnas =
    { pkgs, ... }:
    {
      imports = [
        (self + /hosts/bnas/configuration.nix)
        inputs.agenix.nixosModules.default
        inputs.self.nixosModule
      ];
    };

  flake.nixosConfigurations = {
    bnas = linux "bnas";
  };
}
