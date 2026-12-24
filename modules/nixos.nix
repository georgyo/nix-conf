{
  # Configuration shared by every host.
  flake.modules.nixos.nixos =
    { pkgs, ... }:
    {
      services.dbus.implementation = "broker";

      environment.systemPackages = [
        pkgs.gdu
      ];

      nix.settings = {
        builders-use-substitutes = true;
        always-allow-substitutes = true;
        extra-substituters = [ "https://cache.fu.io" ];
        extra-trusted-public-keys = [
          "georgyo-1:2yY6X+H3y0xp9e94WQsjXlWNDX2ElWWrp5P89pQ9zPM="
        ];
      };

      programs = {
        bash.completion.enable = true;
        mosh.enable = true;
        mtr.enable = true;
        nh.enable = true;
        tmux.enable = true;
        zsh = rec {
          enable = true;
          enableBashCompletion = true;
          shellInit = ''
            source ${pkgs.grml-zsh-config}/etc/zsh/zshrc
          '';
          loginShellInit = shellInit;
          interactiveShellInit = shellInit;
        };
      };

      users.users.root.shell = pkgs.zsh;

      # Hosts add their own groups (and, on hydra, the password hash).
      users.users.shammas = {
        isNormalUser = true;
        createHome = true;
        uid = 1000;
        shell = pkgs.zsh;
        openssh.authorizedKeys.keys = [
          "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIHIR85OQWCKZz8AofJcLO48UnvVlXZaKGlelYOx6WITP shammas@glap"
          "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIKrAxJtkMUjVhFJ2o5UPXbQLn8Q92c3g4xuCjCBtNmnz shammas@bigtower"
          "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIKhItTwa8QPZ+HuLEzAtYzD5U+HmE53QAsahdjHGx8rm 1password"
          "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIGF99yGzL9/m2X8W1ea6gjifSY4s2dinLhUijuYbgfaX georg@DESKTOP-AIUJF2H"
          "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOnJ+uG3t57MAdhYyvZhYULS5XYkqfAxWh//iBGblVaz shammas@gtmlap"
        ];
      };
    };
}
