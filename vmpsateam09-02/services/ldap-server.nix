{
  config,
  lib,
  pkgs,
  ...
}: let
  domain = "psa-team9.cit.tum.de";
  ldapHost = "ldap.${domain}";
  baseDn = "dc=team09,dc=psa,dc=cit,dc=tum,dc=de";
  rootPeerCred = ''dn.exact="gidNumber=0+uidNumber=0,cn=peercred,cn=external,cn=auth"'';

  participants = import ../../common/participants.nix;

  adminPasswordFiles = {
    u_breich = config.sops.secrets."hashed_passwords/basti".path;
    u_xoswal = config.sops.secrets."hashed_passwords/xaver".path;
  };

  bootstrapParticipants = lib.concatStringsSep "\n" (lib.mapAttrsToList (name: user: ''
      add_if_missing "uid=${name},ou=people,${baseDn}" <<EOF
      dn: uid=${name},ou=people,${baseDn}
      objectClass: inetOrgPerson
      objectClass: posixAccount
      objectClass: shadowAccount
      uid: ${name}
      cn: ${name}
      sn: ${name}
      mail: ${name}@team09.psa.cit.tum.de
      uidNumber: ${toString user.uid}
      gidNumber: 100
      homeDirectory: /home/${name}
      loginShell: /run/current-system/sw/bin/bash${lib.optionalString (adminPasswordFiles ? ${name}) "\nuserPassword: {CRYPT}$(tr -d '\\n' < ${adminPasswordFiles.${name}})"}
      EOF
    '')
    participants);

  importScript = pkgs.writeShellApplication {
    name = "psa-ldap-import";
    runtimeInputs = [pkgs.python3 pkgs.openssl pkgs.openldap];
    text = ''
      exec python3 ${../scripts/import_ldap_users.py} "$@"
    '';
  };
in {
  # Only expose LDAPS (636) over the network so unencrypted LDAP (389) is impossible.
  networking.firewall.allowedTCPPorts = [636];

  environment.systemPackages = [importScript];

  services.openldap = {
    enable = true;
    urlList = ["ldaps:///" "ldapi:///"];
    settings = {
      attrs = {
        olcLogLevel = "stats";
        olcTLSCertificateFile = "/var/lib/psa-ldap/server.crt";
        olcTLSCertificateKeyFile = "/var/lib/psa-ldap/server.key";
      };
      children = {
        "cn=schema".includes = [
          "${pkgs.openldap}/etc/schema/core.ldif"
          "${pkgs.openldap}/etc/schema/cosine.ldif"
          "${pkgs.openldap}/etc/schema/nis.ldif"
          "${pkgs.openldap}/etc/schema/inetorgperson.ldif"
        ];
        "olcDatabase={-1}frontend".attrs = {
          objectClass = "olcDatabaseConfig";
          olcDatabase = "{-1}frontend";
          olcAccess = [
            "{0}to * by ${rootPeerCred} manage by * break"
          ];
        };
        "olcDatabase={0}config".attrs = {
          objectClass = "olcDatabaseConfig";
          olcDatabase = "{0}config";
          olcAccess = [
            "{0}to * by ${rootPeerCred} manage by * none"
          ];
        };
        "olcDatabase={1}mdb".attrs = {
          objectClass = ["olcDatabaseConfig" "olcMdbConfig"];
          olcDatabase = "{1}mdb";
          olcDbDirectory = "/var/lib/openldap/db";
          olcSuffix = baseDn;
          olcRootDN = "cn=admin,${baseDn}";
          olcDbIndex = [
            "objectClass eq"
            "uid eq,pres"
            "uidNumber eq"
            "gidNumber eq"
            "cn eq,pres"
            "sn eq,pres,sub"
            "mail eq,pres"
            "employeeNumber eq"
          ];
          # Anonymous binds may only search/read uid (plus entry DN) and authenticate.
          olcAccess = [
            "{0}to attrs=userPassword by ${rootPeerCred} manage by self write by anonymous auth by * none"
            "{1}to attrs=uid by ${rootPeerCred} manage by users read by anonymous read"
            "{2}to attrs=entry by ${rootPeerCred} manage by users read by anonymous read"
            "{3}to * by ${rootPeerCred} manage by users read by * none"
          ];
        };
      };
    };
  };

  # Generate the private key on the VM so it never enters the Nix store.
  systemd.services.psa-ldap-certificate = {
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      StateDirectory = "psa-ldap";
      StateDirectoryMode = "0750";
      Group = config.services.openldap.group;
      UMask = "0027";
    };
    script = ''
      if [ ! -s /var/lib/psa-ldap/server.key ] || \
         ! ${pkgs.openssl}/bin/openssl x509 -in /var/lib/psa-ldap/server.crt -noout -checkhost ${ldapHost} >/dev/null 2>&1; then
        ${pkgs.openssl}/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 365 \
          -subj '/CN=${ldapHost}' \
          -addext 'subjectAltName=DNS:${ldapHost},DNS:vmpsateam09-02.${domain},IP:192.168.9.2' \
          -keyout /var/lib/psa-ldap/server.key -out /var/lib/psa-ldap/server.crt
        chmod 0640 /var/lib/psa-ldap/server.key
      fi
    '';
  };

  systemd.services.openldap = {
    requires = ["psa-ldap-certificate.service"];
    after = ["psa-ldap-certificate.service"];
  };

  # Idempotently seed the DIT, nss bind account, and team participants without overwriting live changes.
  systemd.services.openldap-bootstrap = {
    wantedBy = ["multi-user.target"];
    requires = ["openldap.service"];
    after = ["openldap.service"];
    before = ["nslcd.service"];
    path = [pkgs.openldap pkgs.coreutils];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
    };
    script = ''
      set -euo pipefail

      add_if_missing() {
        local dn="$1"
        if ! ldapsearch -Y EXTERNAL -H ldapi:/// -Q -s base -b "$dn" dn >/dev/null 2>&1; then
          ldapadd -Y EXTERNAL -H ldapi:/// -Q
        else
          cat >/dev/null
        fi
      }

      add_if_missing "${baseDn}" <<EOF
      dn: ${baseDn}
      objectClass: top
      objectClass: dcObject
      objectClass: organization
      dc: team09
      o: PSA Team 09
      EOF

      add_if_missing "ou=people,${baseDn}" <<EOF
      dn: ou=people,${baseDn}
      objectClass: organizationalUnit
      ou: people
      EOF

      add_if_missing "ou=groups,${baseDn}" <<EOF
      dn: ou=groups,${baseDn}
      objectClass: organizationalUnit
      ou: groups
      EOF

      add_if_missing "cn=users,ou=groups,${baseDn}" <<EOF
      dn: cn=users,ou=groups,${baseDn}
      objectClass: posixGroup
      cn: users
      gidNumber: 100
      EOF

      add_if_missing "cn=nss,${baseDn}" <<EOF
      dn: cn=nss,${baseDn}
      objectClass: organizationalRole
      objectClass: simpleSecurityObject
      cn: nss
      userPassword: placeholder
      EOF

      ldappasswd -Y EXTERNAL -H ldapi:/// -Q \
        -s "$(tr -d '\n' < ${config.sops.secrets."ldap/nss_bind_password".path})" \
        "cn=nss,${baseDn}"

      ${bootstrapParticipants}
    '';
  };

  systemd.services.nslcd.after = ["openldap.service" "openldap-bootstrap.service"];
}
