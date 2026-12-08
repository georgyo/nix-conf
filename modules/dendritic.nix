{ inputs, ... }:
{
  # Provides the `flake.modules.<class>.<name>` option that every file under
  # ./modules contributes to (the "dendritic" layout).
  imports = [ inputs.flake-parts.flakeModules.modules ];
}
