# Aufgabe02 - Einrichten eines Netzwerkes und Firewall

## 1. Einrichten des Netzwerkes

### Netzwerkinterfaces

| Interface | Verwendung                        | Konfiguration                                 |
| --------- | --------------------------------- | --------------------------------------------- |
| `enp0s3`  | NAT-Verbindung über VirtualBox    | DHCP, Adresse `10.0.2.15`, Gateway `10.0.2.2` |
| `enp0s8`  | Praktikumsnetz (Team und Transit) | siehe unten                                   |

### Vorgehen unter NixOS

Statt die Adressen und Routen mit `ip addr add` bzw. `ip route add` von Hand zu setzen, deklarieren wir sie in der NixOS-Konfiguration. Mit `networking.useNetworkd = true` (`common/base.nix`) erzeugt NixOS daraus die Datei `/etc/systemd/network/40-enp0s8.network`. `systemd-networkd` richtet die Adressen und Routen bei jedem Start automatisch ein. Damit ist die Konfiguration auch nach einem Neustart vorhanden. Den aktuellen Zustand prüfen wir wie gewohnt mit `ip address` und `ip route`.

### Team-Subnetz `192.168.9.0/24`

| VM               | Adresse(n) auf `enp0s8`                    | Funktion                           |
| ---------------- | ------------------------------------------ | ---------------------------------- |
| `vmpsateam09-01` | `192.168.9.1/24`, `192.168.91.1`–`98.1/24` | Router zu den Teams 1–8            |
| `vmpsateam09-02` | `192.168.9.2/24`                           | Routen zu anderen Teams über VM 01 |

### Verbindung zu anderen Teams

VM 01 ist mit allen anderen Teams verbunden. Da unsere Teamnummer 9 größer als 1–8 ist, ergeben sich die Verbindungs-Subnetze `192.168.9x.0/24`. VM 01 erhält jeweils `192.168.9x.1`, die VM des anderen Teams `192.168.9x.2`.

| Team | Verbindungs-Subnetz | Unsere Adresse | Gegenstelle    | Ziel-Subnetz     |
| ---- | ------------------- | -------------- | -------------- | ---------------- |
| 1    | `192.168.91.0/24`   | `192.168.91.1` | `192.168.91.2` | `192.168.1.0/24` |
| 2    | `192.168.92.0/24`   | `192.168.92.1` | `192.168.92.2` | `192.168.2.0/24` |
| …    | …                   | …              | …              | …                |
| 8    | `192.168.98.0/24`   | `192.168.98.1` | `192.168.98.2` | `192.168.8.0/24` |

`vmpsateam09-01/networking.nix`:

```nix
networking.interfaces.enp0s8 = {
  useDHCP = false;
  ipv4 = {
    addresses =
      [
        {
          address = "192.168.9.1";
          prefixLength = 24;
        }
      ]
      ++ (lib.range 1 8
        |> map toString
        |> map (i: {
          address = "192.168.9${i}.1";
          prefixLength = 24;
        }));
    routes =
      lib.range 1 8
      |> map toString
      |> map (i: {
        address = "192.168.${i}.0";
        prefixLength = 24;
        via = "192.168.9${i}.2";
        options.src = "192.168.9.1";
      });
  };
};

boot.kernel.sysctl = {
  "net.ipv4.ip_forward" = true;
  "net.ipv4.conf.all.send_redirects" = false;
  "net.ipv4.conf.enp0s8.send_redirects" = false;
};
```

`lib.range 1 8` erzeugt die Liste 1..8, die dann für jedes Team zu den ensprechenden Einträgen gemappt wird. Es entstehen also die acht Transit-Adressen `192.168.9x.1/24` sowie acht Routen der Form `192.168.x.0/24 via 192.168.9x.2 src 192.168.9.1`.

Zusätlich mussten folgende Kernel-optionen gesetzt werden:

- `ip_forward`: VM 01 leitet Pakete zwischen VM 02 und den anderen Teams weiter.
- `send_redirects`: Alle Teams teilen sich das Segment an `enp0s8`. Ohne diese Einstellung würde VM 01 ICMP-Redirects verschicken, damit Absender die Gegenstelle direkt ansprechen, also an unserem Router vorbei. Der Kernel sendet Redirects, wenn der Wert für `all` oder für das Interface aktiv ist. Deshalb setzen wir beide auf `0`.

Auf VM 02 führen die Routen zu den anderen Team-Subnetzen und zu den Verbindungs-Subnetzen jeweils über VM 01 (`vmpsateam09-02/networking.nix`):

```nix
networking.interfaces.enp0s8 = {
  useDHCP = false;
  ipv4 = {
    addresses = [
      {
        address = "192.168.9.2";
        prefixLength = 24;
      }
    ];
    routes =
      lib.range 1 8
      |> lib.concatMap (team:
        map (address: {
          inherit address;
          prefixLength = 24;
          via = "192.168.9.1";
        }) [
          "192.168.${toString team}.0"
          "192.168.9${toString team}.0"
        ]);
  };
};
```

Für jedes Team 1–8 entstehen zwei Routen: `192.168.x.0/24 via 192.168.9.1` und `192.168.9x.0/24 via 192.168.9.1`, insgesamt also 16. `concatMap` fügt die Listen der einzelnen Teams zu einer Liste zusammen.

## 2. Firewall

Beide VMs verwenden dieselbe nftables-Firewall aus `common/firewall.nix`:

- **Eingehend**: Die NixOS-Firewall (`networking.firewall`) erzeugt die Tabelle `inet nixos-fw`. Sie verwirft alles außer Antworten auf bestehende Verbindungen und den freigegebenen Ports.
- **Ausgehend und Stateless**: Die eigene Tabelle `inet assignment` enthält die Ausgangsregeln und die Ausnahmen vom Connection Tracking.

### Eingehende Verbindungen

```nix
networking.nftables.enable = true;
networking.firewall = {
  allowedTCPPorts = [22 80 443];
  extraInputRules = ''
    meta l4proto { icmp, ipv6-icmp } accept
  '';
};
```

| Port         | Verhalten                                         |
| ------------ | ------------------------------------------------- |
| TCP 22 (SSH) | erlaubt                                           |
| TCP 80, 443  | erlaubt, **stateless** (ohne Connection Tracking) |
| alle anderen | verworfen (`policy drop`)                         |

**Stateless HTTP(S):** In der `raw`-Priorität, also vor dem Connection Tracking, markieren wir eingehende Pakete an Port 80/443 und die Antworten von diesen Ports mit `notrack`. Der Kernel legt für sie keinen Conntrack-Eintrag an. Die generierte Eingangskette leitet ungetrackte Pakete (`ct state untracked`) an die Portfreigaben weiter. In der Output-Chain erlauben wir die ungetrackten Antworten explizit (siehe unten).

```nft
chain prerouting_raw {
  type filter hook prerouting priority raw; policy accept;
  tcp dport { 80, 443 } notrack
  # ICMP ebenfalls nicht tracken, sonst würden z.B. unaufgeforderte
  # ICMP-Fehlermeldungen als "invalid" verworfen (siehe ICMP).
  meta l4proto { icmp, ipv6-icmp } notrack
}

chain output_raw {
  type filter hook output priority raw; policy accept;
  tcp sport { 80, 443 } notrack
}
```

### Ausgehende Verbindungen

Erlaubt sind:

| Ziel / Verkehr                                    | Freigabe                  |
| ------------------------------------------------- | ------------------------- |
| FMI-Netz `131.159.0.0/16`                         | alle Protokolle und Ports |
| Team-Netze `192.168.1.0/24`–`192.168.9.0/24`      | alle Protokolle und Ports |
| Transit-Netze `192.168.91.0/24`–`192.168.98.0/24` | alle Protokolle und Ports |
| Externe Adresse `1.1.1.1` (Cloudflare DNS)        | nur DNS (UDP/TCP 53)      |
| VirtualBox-NAT `10.0.2.0/24` / Broadcast          | DHCP-Client (UDP 68 → 67) |

Die erlaubten Netze werden einmal definiert und sowohl für die Firewall als auch für die Proxy-Ausnahmen verwendet:

```nix
teamNetworks = lib.range 1 9 |> map (team: "192.168.${toString team}.0/24");
transitNetworks = lib.range 1 8 |> map (team: "192.168.9${toString team}.0/24");
allowedNetworks = ["131.159.0.0/16"] ++ teamNetworks ++ transitNetworks;

externalDnsServer = "1.1.1.1";
```

Tabelle `inet assignment` (Auszug, `${...}` wird beim Erzeugen der Konfiguration durch die Werte oben ersetzt):

```nft
set allowed_networks {
  type ipv4_addr;
  flags interval;
  elements = { ${lib.concatStringsSep ", " allowedNetworks} };
}

chain output {
  type filter hook output priority filter; policy drop;

  oifname "lo" accept
  meta l4proto { icmp, ipv6-icmp } accept
  ct state established,related accept

  # DHCP-Client auf dem VirtualBox-NAT-Netz
  ip daddr { 10.0.2.0/24, 255.255.255.255 } udp sport 68 udp dport 67 accept

  # Stateless Antworten unseres Webservers
  ct state untracked tcp sport { 80, 443 } accept

  # Interne Netze ohne Einschränkung
  ip daddr @allowed_networks accept

  # Einzige externe Freigabe: DNS zu 1.1.1.1
  ip daddr ${externalDnsServer} udp dport 53 accept
  ip daddr ${externalDnsServer} tcp dport 53 accept

  ${config.psa.firewall.extraOutputRules}

  # Alles andere sofort ablehnen statt in einen Timeout laufen zu lassen
  reject with icmpx type admin-prohibited
}
```

`psa.firewall.extraOutputRules` ist eine eigene, standardmäßig leere Option. Über sie können spätere Dienste zusätzliche Ausgangsregeln in ihrem eigenen Modul ergänzen.

### DNS und systemweiter Proxy

Normales Surfen ist nur über den Proxy möglich. NixOS setzt mit `networking.proxy` systemweit die Umgebungsvariablen `http_proxy`, `https_proxy` und `no_proxy`. Für die internen Netze und die Team-Domains wird der Proxy umgangen:

```nix
networking.proxy = {
  default = "http://proxy.cit.tum.de:8080";
  noProxy = lib.concatStringsSep "," (
    ["localhost" "127.0.0.1" "::1"]
    ++ allowedNetworks
    ++ map (team: ".psa-team${toString team}.cit.tum.de") (lib.range 1 9)
  );
};
```

DNS funktioniert, weil die FMI-Nameserver (`131.159.254.1/2`) im erlaubten Netz `131.159.0.0/16` liegen.

### ICMP

ICMP (v4 und v6) ist ein- und ausgehend ohne Einschränkung der Typen erlaubt (`meta l4proto { icmp, ipv6-icmp } accept`). Eingehendes ICMP ist zusätzlich von Connection Tracking ausgenommen (siehe `prerouting_raw` oben). Sonst würde die generierte Regel `ct state invalid drop` unaufgeforderte ICMP-Pakete schon vor der Freigabe verwerfen.
