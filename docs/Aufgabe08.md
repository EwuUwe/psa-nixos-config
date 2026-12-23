# Aufgabe08 - LDAP

In dieser Aufgabe wird auf `vmpsateam09-02` ein verschlüsselter OpenLDAP-Server eingerichtet, beide Team-VMs für die Benutzer-Authentifizierung (NSS/PAM inkl. `passwd`) angebunden sowie ein Python-Importskript für CSV-Benutzerdaten inkl. automatischer X.509-Benutzerzertifikate bereitgestellt.

| Komponente       | Wert                                                                                    |
| ---------------- | --------------------------------------------------------------------------------------- |
| LDAP-Server      | `vmpsateam09-02` (`192.168.9.2`, DNS-Alias `ldap.psa-team9.cit.tum.de`)                 |
| Protokoll & Port | ausschließlich **LDAPS** (`636/tcp`) über Netzwerk; lokal `ldapi:///` für Root          |
| Base DN (Suffix) | `dc=team09,dc=psa,dc=cit,dc=tum,dc=de`                                                  |
| Struktur (DIT)   | `ou=people`, `ou=groups` (`cn=users`, GID `100`), `cn=nss` (Read-Only-Bind für `nslcd`) |
| LDAP-Clients     | `vmpsateam09-01` & `vmpsateam09-02` via `nslcd` (`nss-pam-ldapd`)                       |
| Importskript     | `psa-ldap-import` (`vmpsateam09-02/scripts/import_ldap_users.py`)                       |

## 1. OpenLDAP-Server und DIT-Struktur

### DNS-Eintrag

In der Forward-Zone von Team 09 (`vmpsateam09-01/services/zones/psa-team9.cit.tum.de.zone`) verweist `ldap` per CNAME auf `vmpsateam09-02`:

```dns
ldap                IN  CNAME   vmpsateam09-02.psa-team9.cit.tum.de.
```

### OpenLDAP-Konfiguration (`vmpsateam09-02/services/ldap-server.nix`)

OpenLDAP (`slapd`) wird mit den benötigten Standard-Schemas für Linux-Benutzerkonten und Personen-/Zertifikatsdaten eingerichtet. Die Daten liegen persistent in einer LMDB-Datenbank (`/var/lib/openldap/db`) unter dem Präfix `dc=team09,dc=psa,dc=cit,dc=tum,dc=de`.

```nix
networking.firewall.allowedTCPPorts = [636];

services.openldap = {
  enable = true;
  # Netzwerkseitig nur LDAPS (636); lokal ldapi:/// für Root-Administration (SASL EXTERNAL).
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
        olcSuffix = "dc=team09,dc=psa,dc=cit,dc=tum,dc=de";
        olcRootDN = "cn=admin,dc=team09,dc=psa,dc=cit,dc=tum,dc=de";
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
```

> **Hinweis zu Konfliktfreiheit bei Änderungen/Erweiterungen:**  
> Statt die Datenbank bei jedem Neustart neu zu laden, legt der Oneshot-Service `openldap-bootstrap.service` die Basis-Struktur (`dc=team09,...`, `ou=people`, `ou=groups`, `cn=users`, `cn=nss`) sowie die 18 Praktikumsteilnehmer **idempotent** an (`add_if_missing` prüft vorab per `ldapsearch`). Nachträgliche Passwortänderungen (`passwd`), CSV-Importe oder weitere OUs bleiben über Neustarts und Deployments hinweg erhalten.

## 2. Verschlüsselung (LDAPS) und Zugriffskontrolle (ACLs)

### Selbstsigniertes TLS-Zertifikat

Da `slapd` ausschließlich auf `ldaps:///` (Port 636) und lokalem Unix-Socket `ldapi:///` lauscht und Port 389 in der Firewall geschlossen bleibt, ist unverschlüsselte LDAP-Kommunikation über das Netzwerk ausgeschlossen.

Das selbstsignierte Zertifikat wird vor dem Start von `openldap.service` durch `psa-ldap-certificate.service` direkt auf `vmpsateam09-02` erzeugt:

```bash
openssl req -x509 -newkey rsa:2048 -nodes -days 365 \
  -subj '/CN=ldap.psa-team9.cit.tum.de' \
  -addext 'subjectAltName=DNS:ldap.psa-team9.cit.tum.de,DNS:vmpsateam09-02.psa-team9.cit.tum.de,IP:192.168.9.2' \
  -keyout /var/lib/psa-ldap/server.key -out /var/lib/psa-ldap/server.crt
chmod 0640 /var/lib/psa-ldap/server.key
```

### Zugriffskontrolle (`olcAccess`)

| Rolle                                      | `userPassword`                | `uid` & `entry`           | Alle übrigen Attribute (`cn`, `mail`, `userCertificate`, …) |
| ------------------------------------------ | ----------------------------- | ------------------------- | ----------------------------------------------------------- |
| Lokaler Root (`ldapi:///` via `EXTERNAL`)  | `manage`                      | `manage`                  | `manage`                                                    |
| Eigener Benutzer (`self`)                  | `write` (ermöglicht `passwd`) | `read`                    | `read`                                                      |
| Authentifizierte Benutzer (inkl. `cn=nss`) | `none`                        | `read`                    | `read`                                                      |
| Anonymous Bind                             | `auth` (nur Login-Bind)       | `read` (Suche nach `uid`) | `none`                                                      |

Damit liefert ein anonymer Bind ausschließlich Treffer bei der Suche nach dem Login-Namen (`uid`) und gibt keine weiteren Attribute wie Namen, E-Mail-Adressen, Adressdaten oder Zertifikate preis.

## 3. Team-Benutzer, Client-Authentifizierung und `passwd`

### Benutzerverwaltung (`common/participants.nix` & `common/users.nix`)

Alle 18 Praktikumsteilnehmer (`u_mverho`–`u_xoswal`, UIDs `10000`–`10017`) sind zentral in `common/participants.nix` definiert und werden in LDAP unter `ou=people,dc=team09,dc=psa,dc=cit,dc=tum,dc=de` angelegt:

- **`u_breich` und `u_xoswal`** bleiben zusätzlich als lokale Fallback-Administratoren (`wheel`) in `common/users.nix`, damit administrativer Zugriff auch bei einem LDAP-Ausfall erhalten bleibt. Ihre Passwort-Hashes aus `secrets.yaml` werden beim erstmaligen Bootstrap auch in LDAP hinterlegt.
- **Die übrigen 16 Teilnehmer (`u_mverho`–`u_tstaub`)** sowie **alle CSV-Benutzer** existieren ausschließlich in LDAP. Die bestehenden SSH-Public-Keys der 16 Teilnehmer bleiben über `/etc/ssh/authorized_keys.d/<user>` weiterhin nutzbar.
- In `common/base.nix` wurde `services.openssh.settings.PasswordAuthentication = true` aktiviert, damit sich LDAP-Benutzer per Passwort via SSH an beiden VMs anmelden können.

### LDAP-Client auf beiden VMs (`common/ldap-client.nix`)

Beide VMs binden den LDAP-Server über `nslcd` an die Linux-Benutzerverwaltung an (Benutzer-/Gruppenauflösung über NSS sowie Login und Passwortänderung über PAM). Da anonyme Binds nur `uid` lesen dürfen, authentifiziert sich `nslcd` mit dem dedizierten Read-Only-Konto `cn=nss,dc=team09,dc=psa,dc=cit,dc=tum,dc=de`, dessen Passwort per `sops-nix` aus `secrets.yaml` bereitgestellt wird:

```nix
sops.secrets."ldap/nss_bind_password" = {
  owner = "nslcd";
  restartUnits = ["nslcd.service"];
};

users.ldap = {
  enable = true;
  server = "ldaps://ldap.psa-team9.cit.tum.de";
  base = "dc=team09,dc=psa,dc=cit,dc=tum,dc=de";
  bind = {
    distinguishedName = "cn=nss,dc=team09,dc=psa,dc=cit,dc=tum,dc=de";
    passwordFile = config.sops.secrets."ldap/nss_bind_password".path;
  };
  daemon = {
    enable = true;
    extraConfig = ''
      tls_reqcert allow
    '';
  };
};

environment.etc."openldap/ldap.conf".text = ''
  URI ldaps://ldap.psa-team9.cit.tum.de
  BASE dc=team09,dc=psa,dc=cit,dc=tum,dc=de
  TLS_REQCERT allow
'';
```

Damit können sich LDAP-Benutzer auf beiden VMs anmelden und ihr eigenes Passwort mit `passwd` direkt im LDAP-Server ändern (`by self write` auf `userPassword`).

> **Hinweis zu `u_breich` / `u_xoswal`:** Da die beiden Team-Admins als lokaler Fallback auch in `/etc/passwd` stehen, ändert `passwd` bei ihnen das lokale Passwort. Bei allen reinen LDAP-Benutzern (den 16 übrigen Teilnehmern und allen CSV-Benutzern) aktualisiert `passwd` direkt das Passwort im LDAP-Server.

## 4. CSV-Importskript und X.509-Benutzerzertifikate

Auf `vmpsateam09-02` wird `vmpsateam09-02/scripts/import_ldap_users.py` als Kommando `psa-ldap-import` bereitgestellt, um die Benutzerliste aus `/opt/psa/data/Aufgabe_8/` idempotent in LDAP (`ou=people`) zu importieren:

- **Login & POSIX-Felder:** Aus Vor- und Nachname wird automatisch ein eindeutiger ASCII-Login (`<erster Buchstabe Vorname><Nachname>`) sowie eine Mail-Adresse (`<uid>@team09.psa.cit.tum.de`) gebildet; dazu kommen fortlaufende UIDs ab `20000`, GID `100` (`users`), `/home/<uid>` und Bash als Shell.
- **Personen- und Adressdaten:** Standardfelder (`Vorname`, `Name`, `Straße`, `PLZ`, `Ort`, `Telefon`, `Matrikelnummer`) werden auf die passenden `inetOrgPerson`-Attribute abgebildet (die Matrikelnummer in `employeeNumber` dient zugleich zur Duplikaterkennung). Übrige Felder ohne eigenes Standardattribut (`Geschlecht`, `Geburtsdatum`, `Geburtsort`, `Nationalität`) werden zusammengefasst in `description` gespeichert.

### Automatische X.509-Zertifikatserzeugung (S/MIME)

Beim ersten Lauf erstellt `psa-ldap-import` unter `/var/lib/psa-ldap/user-certs/` eine lokale Team-09-CA (`ca.key` mit Modus `0600` und `ca.crt`). Für jeden importierten Benutzer wird anschließend automatisch ein RSA-2048-Schlüsselpaar (`<uid>.key`, Modus `0600`) und ein von der CA signiertes X.509-Zertifikat (`<uid>.crt`) mit folgenden S/MIME-Erweiterungen erzeugt:

```ini
basicConstraints=CA:FALSE
keyUsage=digitalSignature,nonRepudiation,keyEncipherment
extendedKeyUsage=emailProtection
subjectAltName=email:<uid>@team09.psa.cit.tum.de
```

Nur der öffentliche Teil (das Zertifikat im DER-Format) wird im LDAP-Attribut `userCertificate;binary` hinterlegt; die privaten Schlüssel verbleiben geschützt (`0600`) unter `/var/lib/psa-ldap/user-certs/` auf `vmpsateam09-02`.
