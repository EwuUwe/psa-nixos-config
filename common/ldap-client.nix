{
  config,
  pkgs,
  ...
}: let
  ldapUri = "ldaps://ldap.psa-team9.cit.tum.de";
  ldapBase = "dc=team09,dc=psa,dc=cit,dc=tum,dc=de";
in {
  environment.systemPackages = [pkgs.openldap];

  sops.secrets."ldap/nss_bind_password" = {
    owner = "nslcd";
    restartUnits = ["nslcd.service"];
  };

  # Use a dedicated read-only bind DN because anonymous binds may only search uid.
  users.ldap = {
    enable = true;
    server = ldapUri;
    base = ldapBase;
    bind = {
      distinguishedName = "cn=nss,${ldapBase}";
      passwordFile = config.sops.secrets."ldap/nss_bind_password".path;
    };
    daemon = {
      enable = true;
      extraConfig = ''
        # Self-signed cert is generated on vmpsateam09-02 at runtime.
        tls_reqcert allow
      '';
    };
  };

  environment.variables.LDAPCONF = "/etc/openldap/ldap.conf";

  environment.etc."openldap/ldap.conf".text = ''
    URI ${ldapUri}
    BASE ${ldapBase}
    TLS_REQCERT allow
  '';
}
