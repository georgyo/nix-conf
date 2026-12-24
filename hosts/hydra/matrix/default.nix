{
  config,
  lib,
  pkgs,
  ...
}:

let
  baseUrl = "https://nycr.chat:443";
  clientConfig = {
    "m.homeserver" = {
      "base_url" = baseUrl;
    };
  };
  mkWellKnown = data: ''
    default_type application/json;
    add_header Access-Control-Allow-Origin *;
    return 200 '${builtins.toJSON data}';
  '';
in
{

  imports = [
    ./coturn.nix
    ./heisenbridge.nix
  ];

  sops.secrets = {
    "matrix/heisenbridge-registration.yaml" = {
      format = "binary";
      sopsFile = ./secrets/heisenbridge-registration.yamlb;
      owner = config.users.users.matrix-synapse.name;
      group = config.users.users.matrix-synapse.group;
      restartUnits = [ "matrix-synapse.service" ];
    };
    "matrix/extra-config.yaml" = {
      format = "binary";
      sopsFile = ./secrets/extra-config.yamlb;
      owner = config.users.users.matrix-synapse.name;
      group = config.users.users.matrix-synapse.group;
      restartUnits = [ "matrix-synapse.service" ];
    };
  };

  services.matrix-synapse = {
    enable = true;
    withJemalloc = true;
    log.root.level = "WARNING";
    settings = {
      public_baseurl = "https://nycr.chat/";
      server_name = "nycr.chat";
      app_service_config_files = [
        config.sops.secrets."matrix/heisenbridge-registration.yaml".path
      ];
      presence.enabled = true;
      enable_registration = false;
      turn_uris = [
        "turn:${config.services.coturn.realm}:5349?transport=udp"
        "turn:${config.services.coturn.realm}:5349?transport=tcp"
      ];
      suppress_key_server_warning = true;
      turn_user_lifetime = "1h";
      listeners = [
        {
          bind_addresses = [ "" ];
          port = 8447;
          resources = [
            {
              compress = true;
              names = [ "client" ];
            }
            {
              compress = false;
              names = [ "federation" ];
            }
          ];
          tls = false;
          type = "http";
          x_forwarded = true;
        }
      ];
      email = {
        enable_notifs = true;
        smtp_host = "localhost";
        smtp_port = 25; # SSL: 465, STARTTLS: 587
        require_transport_security = false;
        notif_from = "Your Friendly %(app)s homeserver <noreply@nycr.chat>";
        notif_for_new_users = true;
        # https://github.com/matrix-org/synapse/tree/master/synapse/res/templates
        notif_template_html = "notif_mail.html";
        notif_template_text = "notif_mail.txt";
        expiry_template_html = "notice_expiry.html";
        expiry_template_text = "notice_expiry.txt";
      };
    };
    plugins = with config.services.matrix-synapse.package.plugins; [
      matrix-synapse-ldap3
      matrix-synapse-pam
    ];
    extraConfigFiles = [ config.sops.secrets."matrix/extra-config.yaml".path ];
  };

  services.nginx = {
    virtualHosts."nycr.chat" = {
      listen = [
        {
          addr = "[::]";
          port = 80;
        }
        {
          addr = "0.0.0.0";
          port = 80;
        }
        {
          addr = "[::]";
          port = 443;
          ssl = true;
        }
        {
          addr = "[::]";
          port = 8448;
          ssl = true;
        }
        {
          addr = "0.0.0.0";
          port = 443;
          ssl = true;
        }
        {
          addr = "0.0.0.0";
          port = 8448;
          ssl = true;
        }
      ];
      forceSSL = true;
      enableACME = true;
      quic = true;
      locations."= /.well-known/matrix/client".extraConfig = mkWellKnown clientConfig;
      locations."/".proxyPass = "http://127.0.0.1:8447";
    };
    virtualHosts."www.nycr.chat" = {
      forceSSL = true;
      enableACME = true;
      quic = true;
      locations."= /.well-known/matrix/client".extraConfig = mkWellKnown clientConfig;
      locations."/".proxyPass = "http://127.0.0.1:8447";
    };
    virtualHosts."matrix.nycr.chat" = {
      forceSSL = true;
      enableACME = true;
      quic = true;
      locations."/".proxyPass = "http://127.0.0.1:8447";
    };
  };
}
