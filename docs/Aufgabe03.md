# Aufgabe03 - DNS und DHCP

Auf `vmpsateam09-01` betreiben wir BIND als DNS-Server und dnsmasq als DHCP-Server. VM 02 erhält ihre Netzwerkkonfiguration auf `enp0s8` nun per DHCP; der Netzwerkaufbau aus [Aufgabe02](Aufgabe02.md) bildet dafür die Grundlage.

## 1. DNS-Server

### BIND und eigene Zonen

Wir verwenden BIND, weil er autoritative Zonen, Primary-/Secondary-Betrieb mit Zonentransfers und die gezielte Weiterleitung an andere Team-Server in einem Dienst abdeckt. Die DNS-Konfiguration liegt in `vmpsateam09-01/services/dns-server.nix`.

BIND bindet auf `127.0.0.1` für lokale Anfragen und auf `192.168.9.1` für Clients und andere Teams. Für Anfragen ohne spezifische lokale Zone verwenden wir ausschließlich die beiden CIT/ITO-Nameserver:

```nix
services.bind = {
  enable = true;
  listenOn = ["127.0.0.1" "192.168.9.1"];
  listenOnIpv6 = ["none"];

  # Internal CIT/ITO nameservers.
  forwarders = [
    "131.159.254.1"
    "131.159.254.2"
  ];
  forward = "only";

  # Client networks allowed to use recursive resolution and cached answers.
  cacheNetworks = [
    "127.0.0.0/8"
    "192.168.0.0/16"
  ];
};
```

`cacheNetworks` legt anhand der Quelladresse fest, welche Clients unseren Server für rekursive bzw. weitergeleitete Anfragen und zwischengespeicherte Antworten nutzen dürfen. Damit steht diese Resolver-Funktion nur Loopback und den Praktikumsnetzen zur Verfügung. Abfragen autoritativer Zonen und Zonentransfers haben eigene Freigaberegeln.

Für unsere eigene Domain und das Team-Subnetz ist BIND der Primary. Der Helfer `masterZone` bindet die jeweilige Zonendatei ein und erzeugt eine `allow-transfer`-Freigabe für die angegebenen Netze:

```nix
masterZone = file: {
  inherit file;
  master = true;
  slaves = [
    "127.0.0.1"
    "192.168.0.0/16"
  ];
};
```

Die beiden Einträge unter `services.bind.zones` lauten:

```nix
"psa-team9.cit.tum.de" = masterZone ./zones/psa-team9.cit.tum.de.zone;
"9.168.192.in-addr.arpa" = masterZone ./zones/db.192.168.9;
```

Die Forward-Lookup-Zone `vmpsateam09-01/services/zones/psa-team9.cit.tum.de.zone` ordnet den Adressen unseres Team-Subnetzes (`192.168.9.0/24`) passende VM- und Dienstnamen zu (die Transit-Adressen `192.168.9x.1` und VirtualBox-NAT `10.0.2.15` erhalten keine eigenen DNS-Zonen):

```dns
$TTL 86400
@ IN SOA ns.psa-team9.cit.tum.de. root.psa-team9.cit.tum.de. (
    2026110501 ; Serial (YYYYMMDDNN)
    7200       ; Refresh (2 hours)
    3600       ; Retry (1 hour)
    1209600    ; Expire (2 weeks)
    3600       ; Negative Cache TTL (1 hour)
)

@                   IN  NS      ns.psa-team9.cit.tum.de.
@                   IN  NS      ns.psa-team8.cit.tum.de.
@                   IN  NS      ns.psa-team1.cit.tum.de.

@                   IN  A       192.168.9.1
ns                  IN  A       192.168.9.1
router              IN  A       192.168.9.1
dhcp                IN  A       192.168.9.1

vmpsateam09-01      IN  A       192.168.9.1
vmpsateam09-02      IN  A       192.168.9.2
```

Die Reverse-Lookup-Zone `vmpsateam09-01/services/zones/db.192.168.9` enthält denselben SOA- und NS-Aufbau. Ihre PTR-Einträge ordnen den beiden Adressen die passenden Namen zu:

```dns
1   IN  PTR     ns.psa-team9.cit.tum.de.
1   IN  PTR     router.psa-team9.cit.tum.de.
1   IN  PTR     dhcp.psa-team9.cit.tum.de.
1   IN  PTR     vmpsateam09-01.psa-team9.cit.tum.de.
2   IN  PTR     vmpsateam09-02.psa-team9.cit.tum.de.
```

### Weiterleitung zu anderen Teams

In `vmpsateam09-01/services/dns-server.nix` ist für jedes Team dessen DNS-Server (laut Praktikums-Wiki) hinterlegt. Für die Teams 2 bis 7 erzeugen wir daraus jeweils eine Weiterleitungszone für Namen und für Reverse-Lookups. Die Zonen der Teams 1 und 8 werden lokal als Secondary gehalten.

```nix
teamDnsServers = [
  "192.168.1.1"
  "192.168.2.10"
  "192.168.3.1"
  "192.168.4.2"
  "192.168.5.2"
  "192.168.6.1"
  "192.168.7.3"
  "192.168.8.11"
  "192.168.9.1"
];

# Teamnummern beginnen bei 1, Listenindizes bei 0.
teamDns = team: lib.elemAt teamDnsServers (team - 1);

teamForwardZones = lib.concatMapStrings (team: ''
  zone "psa-team${toString team}.cit.tum.de" {
    type forward;
    forward only;
    forwarders { ${teamDns team}; };
  };
'') (lib.range 2 7);

remoteReverseZones = lib.concatMapStrings (team: ''
  zone "${toString team}.168.192.in-addr.arpa" {
    type forward;
    forward only;
    forwarders { ${teamDns team}; };
  };
'') (lib.range 2 7);
```

`lib.concatMapStrings` wiederholt den jeweiligen `zone`-Block für die Teamnummern `2` bis `7` und setzt per `${...}` Nummer und DNS-IP ein. `services.bind.extraConfig = teamForwardZones + remoteReverseZones;` fügt diese zwölf Blöcke in die BIND-Konfiguration ein. `forward only` beschränkt die jeweilige Zone auf den eingetragenen Team-Server.

### Zonentransfer mit Team 1 und Team 8

Im Praktikum haben wir mit unseren beiden Nachbarteams im Ring (Team 1 und Team 8) gegenseitige Zonentransfers vereinbart. Unter `services.bind.zones` in `vmpsateam09-01/services/dns-server.nix` konfigurieren wir unseren Server als Secondary für die Forward- und Reverse-Lookup-Zonen beider Partner. Mit den lokalen Zonenkopien kann unser Server bei einem vorübergehenden Ausfall des jeweiligen Primary weiterhin autoritativ antworten. `masters` benennt die Quelle; `file` die lokale Kopie der übertragenen Zone:

```nix
"psa-team8.cit.tum.de" = {
  master = false;
  masters = [(teamDns 8)];
  file = "psa-team8.cit.tum.de.zone";
};

"psa-team1.cit.tum.de" = {
  master = false;
  masters = [(teamDns 1)];
  file = "psa-team1.cit.tum.de.zone";
};

"8.168.192.in-addr.arpa" = {
  master = false;
  masters = [(teamDns 8)];
  file = "db.192.168.8";
};

"1.168.192.in-addr.arpa" = {
  master = false;
  masters = [(teamDns 1)];
  file = "db.192.168.1";
};
```

Für unsere eigenen Zonen sind beide Partner als NS eingetragen; `also-notify` benachrichtigt sie aktiv bei Zonenänderungen. Außerdem schalten wir zwei BIND-Standards ab: `empty-zones-enable no` verhindert, dass BINDs eingebaute leere RFC-1918-Reverse-Zonen die Weiterleitung privater `192.168.x`-Reverse-Lookups abfangen; `dnssec-validation no` vermeidet Validierungsfehler bei den unsignierten internen Team-Zonen.

```nix
extraOptions = ''
  empty-zones-enable no;
  dnssec-validation no;

  also-notify {
    ${teamDns 8};
    ${teamDns 1};
  };
'';
```

### Lokaler Resolver und Firewall

VM 01 verwendet den eigenen DNS-Server und unseren Domainnamen als Suchsuffix (`vmpsateam09-01/networking.nix`):

```nix
nameservers = [
  "127.0.0.1"
];
search = [
  "psa-team9.cit.tum.de"
];
```

Damit `systemd-resolved` auf beiden VMs keine DNS-Server über den VirtualBox-NAT-Adapter `enp0s3` bezieht und wirklich alle Anfragen über unseren BIND-Server laufen, deaktivieren wir in `common/base.nix` die Übernahme von DHCP-DNS auf `enp0s3`:

```nix
networking.interfaces.enp0s3.useDHCP = true;
systemd.network.networks."40-enp0s3".dhcpV4Config.UseDNS = false;
```

In `vmpsateam09-01/services/dns-server.nix` öffnen wir DNS für UDP und TCP; TCP wird auch für Zonentransfers benötigt:

```nix
networking.firewall.allowedTCPPorts = [53];
networking.firewall.allowedUDPPorts = [53];
```

## 2. DHCP-Server

### Reservierung und DHCP-Optionen

Für DHCP verwenden wir dnsmasq, weil sich die MAC-Reservierung und die benötigten DHCP-Optionen für unseren einzelnen Client kompakt konfigurieren lassen. Seine DNS-Funktion ist deaktiviert (`port = 0`, `resolveLocalQueries = false`), da BIND die DNS-Zonen verwaltet.

Die Konfiguration in `vmpsateam09-01/services/dhcp-server.nix` beschränkt DHCP auf `enp0s8` und bekannte Clients, damit der Dienst keine Clients anderer Teams bedient. Der Adressbereich ist ausschließlich für feste Zuordnungen vorgesehen. Die Reservierung für die MAC-Adresse von VM 02 hält deren Adresse und Hostnamen mit den statischen DNS-Einträgen konsistent:

```nix
routes =
  lib.range 1 8
  |> lib.concatMap (team: [
    "192.168.${toString team}.0/24,192.168.9.1"
    "192.168.9${toString team}.0/24,192.168.9.1"
  ]);

services.dnsmasq = {
  enable = true;
  resolveLocalQueries = false;
  settings = {
    port = 0; # DNS übernimmt BIND.
    interface = "enp0s8";
    dhcp-range = "192.168.9.0,static,255.255.255.0,12h";
    dhcp-ignore = "tag:!known";
    dhcp-host = [
      "08:00:27:dc:3f:d5,id:*,192.168.9.2,vmpsateam09-02"
    ];
    dhcp-option = [
      "option:netmask,255.255.255.0"
      "option:router,192.168.9.1"
      "option:dns-server,192.168.9.1"
      "option:domain-name,psa-team9.cit.tum.de"
    ];
    dhcp-option-force = [
      # Clients mit Option 121 ignorieren die Router-Option (3).
      # Deshalb muss Option 121 auch die Default-Route enthalten.
      "121,${lib.concatStringsSep "," (routes ++ ["0.0.0.0/0,192.168.9.1"])}"
      "252,http://pac.lrz.de"
    ];
  };
};

networking.firewall.interfaces.enp0s8.allowedUDPPorts = [67];
```

`routes` erzeugt per `lib.range 1 8` und `lib.concatMap` die 16 Routen zu allen anderen Team- und Transit-Subnetzen über `192.168.9.1`, die zusammen mit der Default-Route kommagetrennt in DHCP-Option 121 stehen. `id:*` sorgt dafür, dass die Reservierung anhand der MAC-Adresse zugeordnet wird (auch wenn `systemd-networkd` standardmäßig eine DUID als Client-ID sendet). Mit `dhcp-option-force` werden Option 121 und Option 252 (`http://pac.lrz.de`) auch ohne ausdrückliche Anforderung durch den Client gesendet.

### DHCP auf VM 02

In `vmpsateam09-02/networking.nix` ersetzen wir die statische Konfiguration von `enp0s8` durch DHCP. `systemd-networkd` übernimmt Adresse, Netzmaske, DNS-Server und Routen; `UseDomains` aktiviert den übermittelten Domainnamen als Suchsuffix:

```nix
networking.interfaces.enp0s8.useDHCP = true;

systemd.network.networks."40-enp0s8".dhcpV4Config = {
  # Internetzugriff bevorzugt die Default-Route über VirtualBox-NAT.
  RouteMetric = 2048;
  # Den DHCP-Domainnamen als DNS-Suchsuffix verwenden.
  UseDomains = true;
};
```

Die höhere Routenmetrik gibt der Default-Route über VirtualBox-NAT Vorrang (Standardmetrik `1024`). Die spezifischeren `/24`-Routen zu den Team- und Transit-Subnetzen führen weiterhin über VM 01.

### Firewall

Das DHCP-Modul öffnet UDP-Port 67 nur auf `enp0s8`. Ausgehender Verkehr ist durch die Firewall aus [Aufgabe02](Aufgabe02.md) beschränkt. Deshalb ergänzt `vmpsateam09-01/services/dhcp-server.nix` über `psa.firewall.extraOutputRules` eine Freigabe für die Antworten des Servers (inklusive Broadcasts an noch unkonfigurierte Clients):

```nix
psa.firewall.extraOutputRules = ''
  oifname "enp0s8" udp sport 67 udp dport 68 accept
'';
```
