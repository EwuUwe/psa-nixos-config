## 1. Wahl des Betriebssystems

Wir verwenden **NixOS 26.05** als Betriebssystem.

NixOS bietet durch seine deklarative Konfiguration eine nachvollziehbare, reproduzierbare und versionierbare Systemverwaltung. Updates können bei Problemen problemlos rückgängig gemacht werden, während unerwünschte Abweichungen vom definierten Systemzustand vermieden werden. Zudem ermöglicht NixOS die zentrale Verwaltung und Bereitstellung von Systemkonfigurationen auf entfernten Rechnern. Durch den modularen Aufbau und die gezielte Aktivierung von Diensten lässt sich außerdem ein schlankes und an die Anforderungen des Praktikums angepasstes System realisieren.

---

## 2. Erstellen der Virtuellen Maschine

### Variablen

```bash
export TEAM_NR="09"
export VM_NR="01"
export VM_NAME="vmpsateam${TEAM_NR}-${VM_NR}"   # → vmpsateam09-01
export SSH_PORT="6${TEAM_NR}$((21 + VM_NR))"     # → 60922
export ISO_PATH="/opt/psa/data/ISOs_VMs/nixos-minimal-26.05.11829.a033e66ab94a-x86_64-linux.iso"
```

### VirtualBox-Befehle

```bash
# OVA-Template importieren (konvertiert zu VDI)
VBoxManage import /opt/psa/data/ISOs_VMs/PSA_Template.1GB.ova \
    --vsys 0 --vmname "$VM_NAME" --options importtovdi

# NixOS-ISO einhängen
VBoxManage storageattach "$VM_NAME" \
    --storagectl "IDE" --port 1 --device 0 \
    --type dvddrive --medium "$ISO_PATH"

# Standard-SSH-Portweiterleitung ersetzen
VBoxManage modifyvm "$VM_NAME" --natpf1 delete "ssh"
VBoxManage modifyvm "$VM_NAME" --natpf1 "ssh,tcp,,${SSH_PORT},,22"

# RAM auf 4 GB erhöhen
VBoxManage modifyvm "$VM_NAME" --memory 4096

# CPUs auf 4 erhöhen
VBoxManage modifyvm "$VM_NAME" --cpus 4

# BIOS-Firmware setzen (kein UEFI, da GRUB auf MBR)
VBoxManage modifyvm "$VM_NAME" --firmware bios

VBoxManage startvm "$VM_NAME" --type headless
```

---

## 3. Partitionierung und Installation

```bash
sudo -i

# Minimale Größe der NTFS-Partition ermitteln
ntfsresize --info /dev/sda1

# NTFS-Partition verkleinern
ntfsresize -n --size 39M /dev/sda1   # Dry-Run
ntfsresize    --size 39M /dev/sda1

parted /dev/sda
    resizepart 1 50MB
    quit
ntfsfix -d /dev/sda1

# Neue Root-Partition anlegen
parted /dev/sda
    mkpart primary ext4 60MiB 100%

# Dateisystem erstellen & mounten
mkfs.ext4 -F -L nixos /dev/sda2
mount /dev/disk/by-label/nixos /mnt

# NixOS Hardware-Konfiguration generieren
nixos-generate-config --root /mnt
```

### Partitionslayout nach der Installation

| Partition   | Dateisystem    |
| ----------- | -------------- |
| `/dev/sda1` | NTFS           |
| `/dev/sda2` | ext4 (`nixos`) |

**Begründung zur Partitionierung:** Da NixOS alles unter `/nix/store` verwaltet und keine separate `/home`-, `/var`- oder `/boot`-Partition erfordert, reicht ein einzelnes Root-Dateisystem. GRUB wird direkt in den MBR von `/dev/sda` installiert.

### Initiale `configuration.nix`

Die von `nixos-generate-config` erzeugte Konfiguration wurde minimal angepasst:

```diff
+  boot.loader.grub.enable = true;
+  boot.loader.grub.device = "/dev/sda";
+
+  services.openssh = {
+    enable = true;
+    settings = {
+      PermitRootLogin = "prohibit-password";
+    };
+  };
+
+  users.users.root.openssh.authorizedKeys.keys = [
+    "ssh-ed25519 AAAAXXXXXXX"
+  ];
 }
```

### Installation

```bash
nixos-install
poweroff

# ISO entfernen und VM starten
VBoxManage storageattach "$VM_NAME" \
    --storagectl "IDE" --port 1 --device 0 \
    --type dvddrive --medium emptydrive
VBoxManage startvm "$VM_NAME" --type headless
```

Ab jetzt ist die VM per SSH erreichbar:

```bash
ssh -p 60922 root@psa.in.tum.de
```

---

## 4. NixOS-Konfiguration im Überblick

Die gesamte Systemkonfiguration ist als modulare [Nix Flake](https://github.com/EwuUwe/psa-nixos-config) aufgebaut und wird per `nixos-rebuild --target-host` remote deployed.

### Wichtige Konfigurationsoptionen

Die Grundeinstellungen beider VMs stehen gemeinsam in `common/base.nix`:

```nix
{
  nixpkgs.hostPlatform = "x86_64-linux";

  boot = {
    loader.grub = {
      enable = true;                     # GRUB als Bootloader
      device = "/dev/sda";               # Installation im MBR (kein UEFI)
    };
    supportedFilesystems = ["ntfs"];     # NTFS-Unterstützung für die vorhandene Partition
  };

  networking.useNetworkd = true;         # Netzwerk-configuration über systemd-networkd
  time.timeZone = "Europe/Berlin";

  services.openssh = {
    enable = true;                       # sshd auf Port 22
    settings = {
      PermitRootLogin = "prohibit-password";
      PasswordAuthentication = false;
    };
  };

  security.sudo.execWheelOnly = true;    # sudo nur für Mitglieder der Gruppe wheel executable
  nix.settings.trusted-users = ["@wheel"];  # wheel darf per nixos-rebuild remote deployen
}
```

---

## 5. Dienste

NixOS startet deutlich weniger Dienste als ein typisches Ubuntu-System. Alle aktiven Dienste sind entweder explizit in der Konfiguration aktiviert oder systemd-interne Dienste, die für den Betrieb zwingend erforderlich sind. Folglich sind keine Dienste deaktiviert worden.

| Dienst                      | Beschreibung                                                         |
| --------------------------- | -------------------------------------------------------------------- |
| `dbus-broker.service`       | Inter-Process-Kommunikation zwischen Systemdiensten und Anwendungen. |
| `nix-daemon.service`        | Verarbeitet Nix-Paketmanagement-Operationen und Builds.              |
| `nscd.service`              | Cached Name-Lookups (DNS, Benutzer, Gruppen) zur Beschleunigung.     |
| `sshd.service`              | Ermöglicht SSH-Fernzugriff.                                          |
| `systemd-journald.service`  | Sammelt und speichert System- und Dienst-Logs.                       |
| `systemd-networkd.service`  | Konfiguriert und verwaltet Netzwerkschnittstellen.                   |
| `systemd-oomd.service`      | Überwacht Speicher und beendet ggf. Prozesse.                        |
| `systemd-resolved.service`  | Verwaltet DNS-Auflösung.                                             |
| `systemd-timesyncd.service` | Synchronisiert die Systemuhr mit Netzwerk-Zeitservern.               |

## 6. SSH-Zugang für root

Der öffentliche SSH-Schlüssel des Praktikums wird in `common/users.nix` deklarativ hinterlegt. `PermitRootLogin = "prohibit-password"` (siehe oben) erlaubt root ausschließlich die Anmeldung per Key:

```nix
users.users.root.openssh.authorizedKeys.keys = [
  "ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAABAQC1bL8aC20ERDdJE2NqzIBvs8zXmCbFZ7fh5qXyqGNF7XfdfbsPBfQBSeJoncVfTJRFNYF4E+1Me918QMIpqa9XR4nJYOdOzff1JLYp1Z1X28Dx3//aOir8ziPCvGZShFDXoxLp6MNFIiEpI/IEW9OqxLhKj6YWVEDwK1ons7+pXnPM6Nd9lPd2UeqWWRpuuf9sa2AimQ1ZBJlnp7xHFTxvxdWMkTu6aH0j+aTT1w1+UDN2laS4nsmAJOO2KjeZq6xpbdmj9cjuxBJtM3Dsoq4ZJGdzez7XYhvCTQoQFl/5G0+4FBZeAgL/4ov12flGijZIIaXvmMBkLZRYg3E2m1Rp Praktikum Systemadministration"
];
```

## 7. Benutzerkennungen

Alle Praktikumsteilnehmenden erhalten einen Account auf jeder VM. Die Kennungen werden in `common/users.nix` zentral und deklarativ verwaltet. Das verwendete Namens- und UID-Schema ist unter [Namensschema für User](https://psa.in.tum.de/xwiki/bin/view/PSA%20WiSe%202026%20%202027/Namensschema%20f%C3%BCr%20User/) dokumentiert.

Jede Person ist mit Login-Name, fester UID und SSH-Schlüssel in `common/users.nix` eingetragen. Die UIDs beginnen bei 10000 und werden nie umsortiert, damit Dateibesitzer auf allen Maschinen (und später über NFS) übereinstimmen. Teammitglieder mit Administratorrechten gehören zusätzlich zur Gruppe `wheel` und besitzen ein Passwort (als verschlüsseltes Secret abgelegt); alle anderen können sich nur per SSH-Schlüssel anmelden.

```nix
participants = {
  u_mverho = {
    uid = 10000;
    openssh.authorizedKeys.keys = ["ssh-ed25519 AAAAC3..."];
  };
  # ... weitere Teilnehmende ...
  u_xoswal = {
    uid = 10017;
    extraGroups = ["wheel"];
    hashedPasswordFile = config.sops.secrets."hashed_passwords/xaver".path;
    openssh.authorizedKeys.keys = ["ssh-ed25519 AAAAC3..."];
  };
};
```

Dieselbe `users.nix` wird von allen VMs importiert, daher sind Login-Namen, UIDs und Gruppen über alle Maschinen hinweg identisch.
