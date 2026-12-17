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
    inherit domain;

    config = {
      DATA_FOLDER = "/mnt/raid/vaultwarden";
      SIGNUPS_ALLOWED = false;
      ROCKET_ADDRESS = "127.0.0.1";
      ROCKET_PORT = port;
    };
    environmentFile = config.sops.secrets."vaultwarden/env".path;
    configureNginx = true;
  };

  systemd.services.vaultwarden.serviceConfig.ReadWritePaths = ["/mnt/raid/vaultwarden"];

  services.nginx.virtualHosts.${domain} = {
    sslCertificate = "/var/lib/psa-web/server.crt";
    sslCertificateKey = "/var/lib/psa-web/server.key";
  };
}
