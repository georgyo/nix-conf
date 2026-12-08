{
  # Weekly store garbage collection on every host. Neither host had any, so
  # old generations piled up until someone cleaned by hand. Keeps the five
  # newest generations plus anything from the last two weeks, so there is
  # always something to roll back to.
  flake.modules.nixos.nixos = {
    programs.nh.clean = {
      enable = true;
      dates = "weekly";
      extraArgs = "--keep 5 --keep-since 14d";
    };
  };
}
