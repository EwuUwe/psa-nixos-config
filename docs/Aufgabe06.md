# Aufgabe06 - Webanwendung (Vaultwarden)

- **Externer Zugang:** <https://131.159.74.56:60943/>
- **Interner Zugang:** <https://vault.psa-team9.cit.tum.de/>

## 1. Webanwendung

Als Webanwendung betreiben wir **Vaultwarden** (eine Bitwarden-kompatible Passwortmanager-Implementierung) auf `vmpsateam09-02`. Vaultwarden nutzt eine PostgreSQL-Datenbank, bietet ein Benutzer- und Organisations-Berechtigungskonzept (getrennte Rollen für Administratoren und reguläre Mitglieder sowie geteilte Sammlungen).

## 2. Installation und Konfiguration

### Datenbank-Kooperation

Die PostgreSQL-Datenbank für Vaultwarden wird von **Team 7** bereitgestellt. Die Verbindungsdaten (`DATABASE_URL`) sowie das Admin-Token (`ADMIN_TOKEN`) liegen SOPS-verschlüsselt in `vmpsateam09-02/secrets.yaml` unter `vaultwarden/env` und werden erst zur Laufzeit als Environment-Datei unter `/run/secrets/vaultwarden/env` (nur lesbar für den Benutzer `vaultwarden`) eingebunden.

### Vaultwarden und Nginx Reverse Proxy

Die Dienstkonfiguration liegt in `vmpsateam09-02/services/vaultwarden.nix`:

```nix
domain = "vault.psa-team9.cit.tum.de";

sops.secrets."vaultwarden/env" = {
  owner = "vaultwarden";
  sopsFile = ../secrets.yaml;
  restartUnits = ["vaultwarden.service"];
};

services.vaultwarden = {
  enable = true;
  dbBackend = "postgresql";
  inherit domain;

  config = {
    SIGNUPS_ALLOWED = false;
    ROCKET_ADDRESS = "127.0.0.1";
    ROCKET_PORT = 8222;
  };
  environmentFile = config.sops.secrets."vaultwarden/env".path;
  configureNginx = true;
};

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
```

- Vaultwarden bindet ausschließlich lokal auf `127.0.0.1:8222`; `configureNginx = true` richtet den Nginx-Reverse-Proxy inklusive WebSocket-Weiterleitung und erzwungener HTTPS-Umleitung (`forceSSL`) ein.
- Durch die expliziten `listen`-Einträge bedient Nginx Anfragen an `vault.psa-team9.cit.tum.de` intern auf `192.168.9.2`, ohne die bestehenden Websites aus [Aufgabe04](Aufgabe04.md) zu überschreiben, und nimmt gleichzeitig weitergeleitete Verbindungen über das VirtualBox-NAT-Interface (`0.0.0.0:443`) entgegen.

### DNS und TLS-Zertifikat

In der Forward-Zone `vmpsateam09-01/services/zones/psa-team9.cit.tum.de.zone` ergänzen wir den CNAME für Vaultwarden:

```dns
vault               IN  CNAME   vmpsateam09-02.psa-team9.cit.tum.de.
```

In `vmpsateam09-02/services/webserver.nix` erweitern wir die Subject Alternative Names (SAN) des selbst signierten Zertifikats um `DNS:vault.psa-team9.cit.tum.de` und `IP:131.159.74.56` (die IP-Adresse des Praktikumsservers `psa.in.tum.de`), damit das Zertifikat sowohl intern als auch über die Portweiterleitung passt.

## 3. Erstkonfiguration und Portweiterleitung

### Portweiterleitung

Auf dem Praktikumsserver (`131.159.74.56`) ist für `vmpsateam09-02` eine VirtualBox-NAT-Portweiterleitung von Host-Port `60943` auf Gast-Port `443` eingerichtet. Da Vaultwarden wegen der WebCrypto-API zwingend HTTPS voraussetzt, erfolgt der externe Zugriff direkt über <https://131.159.74.56:60943/>.

### Benutzer, Organisation und Berechtigungen

- Über `SIGNUPS_ALLOWED = false` ist die freie Selbstregistrierung deaktiviert; neue Benutzer können sich nur nach Einladung registrieren.
- Alle Teilnehmer des Praktikums wurden eingeladen und können über <https://131.159.74.56:60943/#/signup> mit ihrer eingeladenen E-Mail-Adresse ein eigenes Master-Passwort vergeben. Jeder Benutzer hat dazu eine entsprechende `README`-Datei im eigenen Home-Verzeichnis erhalten.
- Wir haben eine Organisation **Team 9** mit Beispielinhalten angelegt. Die beiden Teammitglieder (`u_breich`, `u_xoswal`) sowie der Zugang für die Praktikumsleitung sind dort mit administrativen Rechten ausgestattet.
- Die Zugangsdaten für den administrativen Zugang der Praktikumsleitung sind auf `vmpsateam09-02` in `/root/README` (nur für `root` lesbar) hinterlegt.
