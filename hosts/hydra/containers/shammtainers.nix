# The containers that sit on virtbr0 and share ./common.nix.
#
#   shammtainers.<name>.config = { ... };  # NixOS config of the container
#
# expands to `containers.<name>` with the bridge and user-namespace settings
# every one of them uses, the host's pkgs, and ./common.nix, which assigns the
# addresses from its ipam table. Anything else, such as bindMounts, can still
# be set on `containers.<name>` directly.
#
# `config.shammtainers.<name>.ip` is the container's IPv4 address, for the
# host's nginx to proxy to.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  inherit (lib) mkOption types;

  # First address in the ipam entry, without the prefix length.
  ipOf =
    name:
    lib.head (
      lib.splitString "/" (
        lib.head config.containers.${name}.config.systemd.network.networks.eth0.address
      )
    );
in
{
  options.shammtainers = mkOption {
    default = { };
    description = "Containers on virtbr0 that share the base config in ./common.nix.";
    type = types.attrsOf (
      types.submodule (
        { name, ... }:
        {
          options = {
            # Raw rather than deferredModule: the module is handed to the
            # container as written, so it sits at the same depth in the import
            # tree as ./common.nix and merged lists keep a stable order.
            config = mkOption {
              type = types.raw;
              default = { };
              description = "NixOS module for the container, on top of ./common.nix.";
            };
            ip = mkOption {
              type = types.str;
              readOnly = true;
              description = "IPv4 address of the container, from the ipam table in ./common.nix.";
            };
          };
          config.ip = ipOf name;
        }
      )
    );
  };

  config.containers = lib.mapAttrs (name: container: {
    autoStart = true;
    hostBridge = "virtbr0";
    privateNetwork = true;
    extraFlags = [ "-U" ];
    enableTun = true;

    config = {
      nixpkgs.pkgs = pkgs;
      imports = [
        container.config
        (import ./common.nix name)
      ];
    };
  }) config.shammtainers;
}
