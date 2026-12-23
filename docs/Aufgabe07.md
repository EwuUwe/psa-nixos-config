# Aufgabe07 - Fileserver

Auf `vmpsateam09-02` richten wir ein Software-RAID 5 als gemeinsamen Speicher für alle Dienste und Benutzer-Homepages ein, migrieren die bestehenden Daten dorthin und stellen die Home-Verzeichnisse über NFS, SMB/CIFS und Autofs bereit.

## 1. Hardware und RAID

### Virtuelle Festplatten und RAID 5

Auf dem VirtualBox-Host ergänzen wir `vmpsateam09-02` um einen SCSI-Controller (`RAID-SCSI`) und sieben virtuelle Festplatten zu je 2048 MB (`2 GiB`). Im RAID 5 ergibt das sechs Nutzplatten (`12 GiB` brutto, über `10 GiB` nutzbar) bei Ausfallsicherheit für eine einzelne Platte:

```bash
VM_NAME="vmpsateam09-02"
DISK_DIR="/opt/psa/data/VirtualBox.users/go76dom/VirtualBox VMs/$VM_NAME"

mkdir -p "$DISK_DIR"

VBoxManage storagectl "$VM_NAME" --name "RAID-SCSI" --add scsi --controller LSILogic

for i in {0..6}; do
  VBoxManage createmedium disk --filename "$DISK_DIR/raid_disk_${i}.vdi" --size 2048 --format VDI
  VBoxManage storageattach "$VM_NAME" --storagectl "RAID-SCSI" --port "$i" --device 0 --type hdd --medium "$DISK_DIR/raid_disk_${i}.vdi"
done
```

Auf `vmpsateam09-02` legen wir das RAID-5-Array `/dev/md0` an und formatieren es mit `ext4`:

```bash
sudo mdadm --create /dev/md0 --level=5 --raid-devices=7 /dev/sd[b-h]
sudo mkfs.ext4 /dev/md0
```

### Persistente Einbindung in NixOS

In `vmpsateam09-02/configuration.nix` aktivieren wir Software-RAID (`boot.swraid`) mit der Array-UUID aus `mdadm --detail --scan` und binden das Dateisystem per UUID unter `/mnt/raid` ein:

```nix
boot.swraid = {
  enable = true;
  mdadmConf = ''
    MAILADDR root
    ARRAY /dev/md0 metadata=1.2 UUID=aa8ae77b:fba3b311:f8fe3f00:5631ad14
  '';
};

fileSystems."/mnt/raid" = {
  device = "/dev/disk/by-uuid/526c8ca1-324f-499f-9a56-ad0735b4b341";
  fsType = "ext4";
  options = ["defaults" "nofail"];
};
```

`nofail` sorgt dafür, dass die VM im Fehlerfall trotzdem bootfähig bleibt.

## 2. Datenmigration

Alle Benutzer-Home-Verzeichnisse sowie die Datenverzeichnisse der bisherigen Aufgaben werden auf `/mnt/raid` verlegt (per `rsync` bei gestoppten Diensten):

| Dienst / Daten               | Neuer Pfad auf `/mnt/raid`       | Angepasste Datei                                                                  |
| ---------------------------- | -------------------------------- | --------------------------------------------------------------------------------- |
| Home-Verzeichnisse (Team 9)  | `/mnt/raid/home/<user>`          | `vmpsateam09-02/services/fileserver.nix`, `common/autofs.nix`                     |
| Webserver DocumentRoots      | `/mnt/raid/www/{main,web2,web3}` | `vmpsateam09-02/services/webserver.nix`                                           |
| PostgreSQL-Datenverzeichnis  | `/mnt/raid/postgresql/18`        | `vmpsateam09-02/services/database.nix`                                            |
| PostgreSQL-Backups           | `/mnt/raid/backup/postgresql`    | `vmpsateam09-02/services/database.nix`, `vmpsateam09-02/scripts/backup_PSA_05.sh` |
| Vaultwarden-Datenverzeichnis | `/mnt/raid/vaultwarden`          | `vmpsateam09-02/services/vaultwarden.nix`                                         |

In `vmpsateam09-02/services/fileserver.nix` legt `systemd.tmpfiles.rules` die Grundstruktur unter `/mnt/raid` automatisch mit passenden Eigentümern und Rechten an:

```nix
raidMount = "/mnt/raid";
teamUsers = ["u_breich" "u_xoswal"];

systemd.tmpfiles.rules =
  [
    "d ${raidMount} 0755 root root -"
    "d ${raidMount}/home 0755 root root -"
    "d ${raidMount}/www 0755 root root -"
    "d ${raidMount}/postgresql 0700 postgres postgres -"
    "d ${raidMount}/backup 0755 root root -"
    "d ${raidMount}/vaultwarden 0700 vaultwarden vaultwarden -"
  ]
  ++ map (user: "d ${raidMount}/home/${user} 0700 ${user} users -") teamUsers;
```

In den einzelnen Diensten verweisen die Pfade auf das RAID:

- **Webserver (`vmpsateam09-02/services/webserver.nix`)**: Die drei vHosts nutzen `/mnt/raid/www/{main,web2,web3}`; `tmpfiles` kopiert die statischen Inhalte bei Bedarf dorthin (`C`-Regel) und pflegt `.html-data`, `.cgi-bin` sowie die Traverse-ACL für Nginx unter `/mnt/raid/home/<user>`.
- **PostgreSQL (`vmpsateam09-02/services/database.nix`, `backup_PSA_05.sh`)**: `services.postgresql.dataDir = "/mnt/raid/postgresql/18"` und `backup_root=/mnt/raid/backup/postgresql`.
- **Vaultwarden (`vmpsateam09-02/services/vaultwarden.nix`)**: `DATA_FOLDER = "/mnt/raid/vaultwarden"` samt `ReadWritePaths = ["/mnt/raid/vaultwarden"]` für die systemd-Sandbox.
- **Benutzer (`common/users.nix`)**: `createHome = false` für die Praktikumsteilnehmer, damit lokale Home-Verzeichnisse nicht mit dem `/home`-Automount kollidieren.

## 3. Dienste

### DNS

In `vmpsateam09-01/services/zones/psa-team9.cit.tum.de.zone` ergänzen wir den CNAME für den Fileserver:

```dns
fileserver          IN  CNAME   vmpsateam09-02.psa-team9.cit.tum.de.
```

### NFS und Firewall

In `vmpsateam09-02/services/fileserver.nix` exportieren wir `/mnt/raid/home` per NFS ausschließlich an alle Team- und Transit-Netze (`192.168.1.0/24`–`192.168.9.0/24` und `192.168.91.0/24`–`192.168.98.0/24`).

```nix
teamNetworks = lib.range 1 9 |> map (team: "192.168.${toString team}.0/24");
transitNetworks = lib.range 1 8 |> map (team: "192.168.9${toString team}.0/24");
nfsNetworks = teamNetworks ++ transitNetworks;

nfsExportOpts = "(rw,sync,no_subtree_check,root_squash)";
nfsExportLine = path: "${path} " + lib.concatMapStringsSep " " (net: "${net}${nfsExportOpts}") nfsNetworks;

services.nfs.server = {
  enable = true;
  statdPort = 4000;
  lockdPort = 4001;
  mountdPort = 4002;
  exports = ''
    ${nfsExportLine "${raidMount}/home"}
  '';
};

networking.firewall.extraInputRules = ''
  ip saddr { ${lib.concatStringsSep ", " nfsNetworks} } tcp dport { 111, 2049, 4000, 4001, 4002 } accept
  ip saddr { ${lib.concatStringsSep ", " nfsNetworks} } udp dport { 111, 2049, 4000, 4001, 4002 } accept
'';
```

`nfsExportLine` setzt den Pfad und alle 17 erlaubten Subnetze mit denselben Export-Optionen zu einer `/etc/exports`-Zeile zusammen. Ausgehender NFS- und SMB-Verkehr zu den Fileservern der anderen Teams ist bereits über `allowed_networks` in `common/firewall.nix` ([Aufgabe02](Aufgabe02.md)) erlaubt.

### SMB/CIFS (Samba)

Samba stellt die Home-Verzeichnisse in `vmpsateam09-02/services/fileserver.nix` über die `homes`-Freigabe mit zwingender Benutzer- und Passwort-Authentifizierung bereit:

```nix
services.samba = {
  enable = true;
  openFirewall = true;
  settings = {
    global = {
      workgroup = "WORKGROUP";
      "server string" = "vmpsateam09-02";
      security = "user";
      "map to guest" = "never";
      "server min protocol" = "SMB2";
      "invalid users" = ["root"];
    };
    homes = {
      comment = "Home Directories";
      path = "${raidMount}/home/%S";
      browseable = "no";
      "read only" = "no";
      "valid users" = "%S";
      "create mask" = "0700";
      "directory mask" = "0700";
    };
  };
};
```

- `security = "user"` und `map to guest = "never"` verweigern anonymen bzw. Gast-Zugriff.
- `valid users = "%S"` beschränkt jede Home-Freigabe auf den jeweils angemeldeten Benutzer; `root` ist gesperrt.
- `openFirewall = true` öffnet die Samba-Ports (TCP 139/445, UDP 137/138).
- Die Samba-Konten für unsere Team-Benutzer (`u_breich`, `u_xoswal`) wurden einmalig auf `vmpsateam09-02` mit `sudo smbpasswd -a <user>` angelegt; danach kann jeder Benutzer sein Samba-Passwort mit `smbpasswd` selbst ändern.

### Autofs

In `common/autofs.nix` konfigurieren wir Autofs für `/home` auf beiden Team-VMs. Für unsere eigenen Team-Benutzer (`u_breich`, `u_xoswal`) verwendet VM 02 direkt einen lokalen Bind-Mount auf `/mnt/raid/home/<user>`, während VM 01 per NFS von `192.168.9.2` mountet. Die Home-Verzeichnisse der anderen Teams werden laut Praktikums-Wiki direkt von deren Fileservern eingebunden:

```nix
isFileserver = config.networking.hostName == "vmpsateam09-02";
fileserverHost = "192.168.9.2";
localExportBase = "/mnt/raid/home";
team9Users = ["u_breich" "u_xoswal"];

remoteHomes = {
  # Team 1
  u_rzeitt = { opts = "fstype=nfs,rw,soft,intr,vers=4"; target = "192.168.1.3:/srv/data/home/u_rzeitt"; };
  u_mverho = { opts = "fstype=nfs,rw,soft,intr,vers=4"; target = "192.168.1.3:/srv/data/home/u_mverho"; };
 ...
};

team9Entries =
  map (
    user:
      if isFileserver
      then "${user} -fstype=none,bind :${localExportBase}/${user}"
      else "${user} -fstype=nfs,rw,soft,intr ${fileserverHost}:${localExportBase}/${user}"
  )
  team9Users;

remoteEntries = lib.mapAttrsToList (user: cfg: "${user} -${cfg.opts} ${cfg.target}") remoteHomes;

autoHome = pkgs.writeText "auto.home" (
  lib.concatStringsSep "\n" (team9Entries ++ remoteEntries) + "\n"
);

services.rpcbind.enable = true;
services.autofs = {
  enable = true;
  timeout = 60;
  autoMaster = ''
    /home ${autoHome}
  '';
};
```

`pkgs.writeText` erzeugt daraus die Autofs-Map-Datei `auto.home` und trägt sie in `/etc/auto.master` für `/home` ein. `services.rpcbind.enable = true` aktiviert den RPC-Portmapper (Port 111), den NFSv3-Clients für Mount- und Locking-Dienste (`mountd`/`statd`) benötigen. Durch `soft,intr` hängen Zugriffe nicht dauerhaft, falls der Fileserver eines anderen Teams zeitweise nicht erreichbar ist.
