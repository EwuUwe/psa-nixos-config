{config, ...}: let
  domain = "vault.psa-team9.cit.tum.de";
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
      ROCKET_PORT = 8222;
    };
    environmentFile = config.sops.secrets."vaultwarden/env".path;
    configureNginx = true;
  };

  systemd.services.vaultwarden.serviceConfig.ReadWritePaths = ["/mnt/raid/vaultwarden"];

  services.nginx.virtualHosts.${domain} = {
    # Serve vault.<domain> internally on 192.168.9.2 and catch VirtualBox NAT port-forwards on 0.0.0.0.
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
      {
        addr = "0.0.0.0";
        port = 80;
      }
      {
        addr = "0.0.0.0";
        port = 443;
        ssl = true;
      }
    ];
    sslCertificate = "/var/lib/psa-web/server.crt";
    sslCertificateKey = "/var/lib/psa-web/server.key";
  };
}
