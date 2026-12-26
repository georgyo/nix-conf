{
  config,
  lib,
  pkgs,
  ...
}:

let
  my-python-packages = python-packages: with python-packages; [ setuptools ];
  # The system path installs "doc" outputs. CPython's Doc/conf.py names
  # tools/static/search_scorer.js relative to Doc/, but Sphinx 9.2 opens it
  # relative to the working directory, which is the source root in nixpkgs.
  # Drop the doc override once nixpkgs' python3.doc builds again.
  my-python3 = pkgs.python3.withPackages my-python-packages // {
    doc = pkgs.python3.doc.overrideAttrs (old: {
      postPatch = (old.postPatch or "") + ''
        ln -s Doc/tools tools
      '';
    });
  };
in
{
  # List packages installed in system profile. To search, run:
  # $ nix search wget
  environment.systemPackages = with pkgs; [
    wget
    gnugrep
    ripgrep
    vim
    curl
    htop
    dool
    whois
    my-python3
    wireguard-tools
    lsof
    lsb-release
    jq
    yq
    tcpdump
    git
    tig
    gh
    usql
    btrfs-progs
    nftables
    openssl
    nixpkgs-fmt
    graphviz-nox
    gnupg
    grml-zsh-config
    atuin
    rclone
    restic
    iftop
    ncdu

    ghostty.terminfo # Strictly for TERM happiness
  ];
  environment.variables = {
    EDITOR = "nvim";
    VISUAL = "nvim";
    LESS = "FRX";
  };

  programs.neovim = {
    enable = true;
    defaultEditor = true;
    viAlias = true;
  };

}
