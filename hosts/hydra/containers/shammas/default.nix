{ config, pkgs, ... }:
{
  containers.shammas = {
    autoStart = true;
    hostBridge = "virtbr0";
    privateNetwork = true;
    extraFlags = [ "-U" ];
    enableTun = true;

    config =
      { ... }:
      {
        nixpkgs.pkgs = pkgs;
        imports = [ (import ../common.nix "shammas") ];

        networking.firewall.allowedUDPPorts = [ 443 ];

        services.nginx = {
          enable = true;
          virtualHosts = {
            "shamm.as" = {
              serverAliases = [
                "www.shamm.as"
                "scalable.io"
                "www.scalable.io"
              ];
              forceSSL = true;
              enableACME = true;
              quic = true;
              root = ./static_sites/shamm.as;
              default = true;
              # OIDC issuer discovery (RFC 7033) for Tailscale custom OIDC.
              # Any acct:<user>@shamm.as points at Pocket ID, which decides
              # who can actually log in. Anything else is a 404.
              locations."= /.well-known/webfinger".extraConfig = ''
                default_type application/jrd+json;
                add_header Access-Control-Allow-Origin "*" always;
                if ($arg_resource ~* "^acct(?::|%3A)([a-z0-9._+-]+)(?:@|%40)shamm\.as$") {
                  return 200 '{"subject":"acct:$1@shamm.as","links":[{"rel":"http://openid.net/specs/connect/1.0/issuer","href":"https://auth.shamm.as"}]}';
                }
                return 404;
              '';
            };
            "blog.shamm.as" = {
              forceSSL = true;
              enableACME = true;
              quic = true;
              root = pkgs.blog_shamm_as;
            };
            "hackerfoundation.org" = {
              serverAliases = [ "www.hackerfoundation.org" ];
              forceSSL = true;
              enableACME = true;
              quic = true;
              root = ./static_sites/hackerfoundation.org;
            };
            "openpgpkey.shamm.as" = {
              serverAliases = [ "www.openpgpkey.shamm.as" ];
              forceSSL = true;
              enableACME = true;
              quic = true;
              root = ./static_sites/openpgpkey.shamm.as;
            };
            "xn--xj8h.ws" = {
              serverAliases = [ "www.xn--xj8h.ws" ];
              forceSSL = true;
              enableACME = true;
              quic = true;
              root = ./static_sites/xn--xj8h.ws;
            };
          };
        };
      };
  };
}
