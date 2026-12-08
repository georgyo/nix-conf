# Exposes `githubActions`: the CI matrix for .github/workflows/build.yml, one
# job per check.
{
  inputs,
  lib,
  self,
  ...
}:
{
  flake.githubActions = inputs.nix-github-actions.lib.mkGithubMatrix {
    checks = lib.getAttrs [ "x86_64-linux" ] self.checks;
  };
}
