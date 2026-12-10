{config, ...}: let
  domain = "vault.psa-team9.cit.tum.de";
  port = 8222;
in {
  sops.secrets = {
    "vaultwarden/env" = {
      owner = "vaultwarden";
      sopsFile = ../secrets.yaml;
      restartUnits = ["vaultwarden.service"];
    };
  };

  services.vaultwarden = {
    enable = true;
    dbBackend = "postgresql";
    config = {
      DOMAIN = "https://${domain}";
      SIGNUPS_ALLOWED = false;
      ROCKET_ADDRESS = "127.0.0.1";
      ROCKET_PORT = port;
    };
    environmentFile = config.sops.secrets."vaultwarden/env".path;
  };

  services.nginx = {
    recommendedProxySettings = true;
    virtualHosts.${domain} = {
      forceSSL = true;
      listen = [
        {
          addr = "192.168.9.2";
          port = 80;
        }
        {
          addr = "192.168.9.2";
          port = 443;
          ssl = true;
        }
      ];
      sslCertificate = "/var/lib/psa-web/server.crt";
      sslCertificateKey = "/var/lib/psa-web/server.key";
      locations."/" = {
        proxyPass = "http://127.0.0.1:${toString port}";
        proxyWebsockets = true;
      };
    };
  };
}
