# Aufgabe04 - Webserver und Logfiles

Auf `vmpsateam09-02` betreiben wir Nginx als Webserver für drei unabhängige Websites über HTTP und HTTPS, inklusive Benutzer-Homepages mit benutzerisoliertem CGI sowie datenschutzgerechtem Logging und täglicher Log-Rotation.

## 1. Webserver

Wir verwenden Nginx als Webserver. Die Konfiguration liegt in `vmpsateam09-02/services/webserver.nix`.

| Website                | URL                                              | IP-Adresse                 | DNS-Eintrag                | Document Root   |
| ---------------------- | ------------------------------------------------ | -------------------------- | -------------------------- | --------------- |
| Website 1 (Hauptseite) | `http(s)://vmpsateam09-02.psa-team9.cit.tum.de/` | `192.168.9.2` (Default)    | `A` (`vmpsateam09-02`)     | `websites/main` |
| Website 2 (CNAME)      | `http(s)://web2.psa-team9.cit.tum.de/`           | `192.168.9.2` (Name-based) | `CNAME` → `vmpsateam09-02` | `websites/web2` |
| Website 3 (Eigene IP)  | `http(s)://web3.psa-team9.cit.tum.de/`           | `192.168.9.3` (Default)    | `A` + `PTR` (`web3`)       | `websites/web3` |

### Zweite IP-Adresse und DNS-Einträge

In `vmpsateam09-02/networking.nix` erhält `enp0s8` zusätzlich zur per DHCP bezogenen Adresse `192.168.9.2/24` die statische Adresse `192.168.9.3/24`:

```nix
networking.interfaces.enp0s8.useDHCP = true;
networking.interfaces.enp0s8.ipv4.addresses = [
  {
    address = "192.168.9.3";
    prefixLength = 24;
  }
];
```

In der Forward-Zone `vmpsateam09-01/services/zones/psa-team9.cit.tum.de.zone` ergänzen wir den CNAME für Website 2 und den A-Record für Website 3:

```dns
web2                IN  CNAME   vmpsateam09-02.psa-team9.cit.tum.de.
web3                IN  A       192.168.9.3
```

In der Reverse-Zone `vmpsateam09-01/services/zones/db.192.168.9` kommt der passende PTR-Eintrag hinzu:

```dns
3   IN  PTR     web3.psa-team9.cit.tum.de.
```

### Virtual Hosts und statische Inhalte

Der Helfer `site` erzeugt in `vmpsateam09-02/services/webserver.nix` die gemeinsame Grundkonfiguration für HTTP (Port 80) und HTTPS (Port 443) auf einer festen IP-Adresse. Die drei Virtual Hosts nutzen jeweils ein eigenes Verzeichnis unter `vmpsateam09-02/websites/{main,web2,web3}` mit klar unterscheidbarer `index.html`:

```nix
domain = "psa-team9.cit.tum.de";
mainHost = "vmpsateam09-02.${domain}";

site = ip: root: {
  addSSL = true;
  listen = [
    {
      addr = ip;
      port = 80;
    }
    {
      addr = ip;
      port = 443;
      ssl = true;
    }
  ];
  sslCertificate = "/var/lib/psa-web/server.crt";
  sslCertificateKey = "/var/lib/psa-web/server.key";
  inherit root;
};

services.nginx = {
  enable = true;
  virtualHosts = {
    "${mainHost}" =
      (site "192.168.9.2" ../websites/main)
      // {
        default = true;
        locations = userLocations;
      };
    "web2.${domain}" = site "192.168.9.2" ../websites/web2;
    "web3.${domain}" =
      (site "192.168.9.3" ../websites/web3)
      // {
        default = true;
      };
  };
};
```

Der Operator `//` erweitert das von `site` erzeugte Attributset um hostspezifische Optionen. Durch `default = true` beantwortet Website 1 sowohl Anfragen an `vmpsateam09-02.psa-team9.cit.tum.de` als auch direkte Zugriffe auf `192.168.9.2`, während `web2.psa-team9.cit.tum.de` namensbasiert über den `Host`-Header zugeordnet wird. Website 3 ist als Default-Host an `192.168.9.3` gebunden und sowohl über `web3.psa-team9.cit.tum.de` als auch direkt über `192.168.9.3` erreichbar.

Da Nginx an konkrete IP-Adressen (`192.168.9.2` per DHCP und `192.168.9.3`) bindet und statische Benutzer-Homepages unter `/home` ausliefert, passen wir die systemd-Unit an:

```nix
systemd.services.nginx = {
  requires = ["psa-web-certificate.service"];
  wants = ["network-online.target"];
  after = ["psa-web-certificate.service" "network-online.target"];
  # NixOS setzt standardmäßig ProtectHome = true, wodurch /home für Nginx unsichtbar wäre.
  serviceConfig.ProtectHome = lib.mkForce "read-only";
};
```

`lib.mkForce` überschreibt den NixOS-Standardwert (`true`), sodass Nginx Dateien in `/home` lesend ausliefern kann, ohne dort Schreibrechte zu erhalten.

### Selbst signiertes TLS-Zertifikat

Um den privaten Schlüssel nicht im weltweit lesbaren `/nix/store` abzulegen, erzeugt der systemd-Oneshot-Dienst `psa-web-certificate` in `vmpsateam09-02/services/webserver.nix` das selbst signierte Zertifikat einmalig unter `/var/lib/psa-web/`. Fehlt der Schlüssel oder einer der konfigurierten Hostnamen im Zertifikat, wird es neu erstellt:

```nix
systemd.services.psa-web-certificate = {
  serviceConfig = {
    Type = "oneshot";
    RemainAfterExit = true;
    StateDirectory = "psa-web";
    StateDirectoryMode = "0750";
    Group = nginx.group;
    UMask = "0027";
  };
  script = ''
    if [ ! -s /var/lib/psa-web/server.key ] || \
       ! ${pkgs.openssl}/bin/openssl x509 -in /var/lib/psa-web/server.crt -noout -checkhost ${mainHost} >/dev/null 2>&1 || \
       ! ${pkgs.openssl}/bin/openssl x509 -in /var/lib/psa-web/server.crt -noout -checkhost web2.${domain} >/dev/null 2>&1 || \
       ! ${pkgs.openssl}/bin/openssl x509 -in /var/lib/psa-web/server.crt -noout -checkhost web3.${domain} >/dev/null 2>&1; then
      ${pkgs.openssl}/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 365 \
        -subj '/CN=${mainHost}' \
        -addext 'subjectAltName=DNS:${mainHost},DNS:web2.${domain},DNS:web3.${domain},IP:192.168.9.2,IP:192.168.9.3' \
        -keyout /var/lib/psa-web/server.key -out /var/lib/psa-web/server.crt
      chmod 0640 /var/lib/psa-web/server.key
    fi
  '';
};
```

Durch `StateDirectoryMode = "0750"`, `Group = nginx.group` und `chmod 0640` können nur `root` und die Gruppe `nginx` den privaten Schlüssel lesen. Alle drei DNS-Namen sowie beide IP-Adressen sind als Subject Alternative Names (SAN) eingetragen.

### Benutzer-Homepages und CGI pro Benutzer

Für alle regulären Benutzer auf VM 02 (`config.users.users` gefiltert nach `isNormalUser`) erzeugt `vmpsateam09-02/services/webserver.nix` automatisch die passenden Nginx-`location`-Blöcke, benutzerisolierte `fcgiwrap`-Instanzen und die benötigten Verzeichnisse:

```nix
users = lib.filterAttrs (_: user: user.isNormalUser) config.users.users;

userLocations =
  lib.concatMapAttrs (name: user: {
    "= /~${name}".return = "301 /~${name}/";
    "/~${name}/".alias = "${user.home}/.html-data/";
    "^~ /~${name}/cgi-bin/" = {
      alias = "${user.home}/.cgi-bin/";
      extraConfig = ''
        include ${pkgs.nginx}/conf/fastcgi_params;
        fastcgi_param SCRIPT_FILENAME $request_filename;
        fastcgi_pass unix:/run/fcgiwrap-${name}.sock;
      '';
    };
  })
  users;
```

`lib.concatMapAttrs` erzeugt pro Benutzer drei Regeln auf Website 1:

1. `/~<Login>` leitet per `301` auf `/~<Login>/` weiter.
2. `/~<Login>/` liefert statische Inhalte aus `$HOME/.html-data/` aus.
3. `/~<Login>/cgi-bin/...` übergibt dynamische Skripte aus `$HOME/.cgi-bin/` per FastCGI an einen benutzerspezifischen `fcgiwrap`-Socket.

Da Nginx CGI-Skripte nicht selbst unter wechselnden Benutzerkennungen starten kann, konfigurieren wir pro Benutzer eine eigene socket-aktivierte `fcgiwrap`-Instanz:

```nix
services.fcgiwrap.instances =
  lib.mapAttrs (name: user: {
    process = {
      user = name;
      group = user.group;
    };
    socket = {
      address = "/run/fcgiwrap-${name}.sock";
      user = nginx.user;
      group = nginx.group;
      mode = "0600";
    };
  })
  users;
```

Der jeweilige `fcgiwrap`-Prozess läuft unter der Kennung und Gruppe des Benutzers (`process.user` / `process.group`), sodass jedes CGI-Skript exakt die Rechte seines Eigentümers besitzt. Der zugehörige Unix-Socket `/run/fcgiwrap-<Login>.sock` gehört `nginx:nginx` (`0600`), damit nur Nginx Anfragen weiterleiten darf.

Über `systemd.tmpfiles.rules` legt systemd beim Systemstart die Verzeichnisse und Rechte automatisch an:

```nix
systemd.tmpfiles.rules = lib.concatLists (lib.mapAttrsToList (name: user: [
    "a+ ${user.home} - - - - u:${nginx.user}:--x"
    "d ${user.home}/.html-data 0755 ${name} ${user.group} -"
    "d ${user.home}/.cgi-bin 0700 ${name} ${user.group} -"
  ])
  users);
```

- `a+ ... u:nginx:--x` erteilt Nginx per POSIX-ACL ausschließlich Traverse-Rechte auf das Home-Verzeichnis (ohne Lese- oder Listing-Rechte für `$HOME`).
- `.html-data` (`0755`) ist für Nginx lesbar.
- `.cgi-bin` (`0700`) ist nur für den jeweiligen Benutzer les- und ausführbar; die Ausführung übernimmt ausschließlich dessen `fcgiwrap`-Prozess.

## 2. Logfiles

### Datenschutzgerechtes Access-Log und Fehler-Log

In `vmpsateam09-02/services/webserver.nix` definieren wir ein eigenes Log-Format `privacy` für das Zugriffs-Log, das die Client-IP-Adresse (`$remote_addr`) vollständig auslässt. Das Fehler-Log nutzt weiterhin das Nginx-Standardformat und protokolliert damit die vollständige IP-Adresse (`client: ...`):

```nix
services.nginx = {
  logError = "/var/log/nginx/error.log warn";
  commonHttpConfig = ''
    log_format privacy '[$time_local] "$request_method $uri $server_protocol" $status $body_bytes_sent';
    access_log /var/log/nginx/access.log privacy;
  '';
};
```

### Tägliche Log-Rotation

Für die Rotation verwenden wir `logrotate` (in NixOS über einen stündlichen systemd-Timer gesteuert, wobei `daily`-Regeln anhand von `/var/lib/logrotate.status` höchstens einmal pro Tag rotiert werden):

```nix
rotation = {
  frequency = "daily";
  ifempty = true;
  missingok = true;
  compress = true;
  su = "${nginx.user} ${nginx.group}";
  postrotate = ''
    ${pkgs.systemd}/bin/systemctl kill --kill-whom=main --signal=USR1 nginx.service || true
  '';
};

services.logrotate.settings = {
  # NixOS-Standardregel für Nginx (wöchentliche Rotation) deaktivieren.
  nginx.enable = false;
  psa-access =
    rotation
    // {
      files = ["/var/log/nginx/access.log"];
      rotate = 5;
      maxage = 5;
    };
  psa-error =
    rotation
    // {
      files = ["/var/log/nginx/error.log"];
      rotate = 1;
      maxage = 1;
    };
};
```

- Zugriffs-Logs (`/var/log/nginx/access.log`) werden täglich rotiert, komprimiert und nach 5 Tagen gelöscht (`rotate = 5`, `maxage = 5`).
- Fehler-Logs (`/var/log/nginx/error.log`) werden täglich rotiert, komprimiert und bereits nach 1 Tag gelöscht (`rotate = 1`, `maxage = 1`).
- `postrotate` sendet `SIGUSR1` an den Nginx-Hauptprozess, damit Nginx die neu angelegten Log-Dateien ohne Dienstunterbrechung öffnet.
