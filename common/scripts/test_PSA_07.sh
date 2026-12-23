#!/usr/bin/env bash
source /root/psa_test_lib.sh
require_root

if [[ "$(hostname -s)" == "vmpsateam09-02" ]]; then
  section "1. RAID 5 and migrated directories"
  show "RAID status (/proc/mdstat)" cat /proc/mdstat
  check "/mnt/raid is mounted" mountpoint -q /mnt/raid
  show "Disk space on /mnt/raid" df -h /mnt/raid
  check "Migrated directories exist" \
    ls -ld /mnt/raid/home /mnt/raid/www /mnt/raid/postgresql/18 /mnt/raid/backup/postgresql /mnt/raid/vaultwarden

  section "2. NFS and Samba services"
  check "nfs-server active" systemctl is-active --quiet nfs-server
  check "samba-smbd active" systemctl is-active --quiet samba-smbd
  show "Active NFS exports" exportfs -v
  show "Samba configuration" testparm -s
  check_fail "Anonymous SMB access to u_breich rejected" \
    smbclient -N //127.0.0.1/u_breich -c exit
fi

section "3. Autofs and NFS mounts"
check "autofs active" systemctl is-active --quiet autofs
show "NFS exports visible from 192.168.9.2" showmount -e 192.168.9.2
check "Team 9 home /home/u_breich mounts via autofs" \
  bash -c "su -s /bin/sh u_breich -c 'ls /home/u_breich >/dev/null' && findmnt /home/u_breich"
show "Autofs map (auto.home)" \
  bash -c 'master=$(systemctl cat autofs.service | grep -o "/nix/store/[^ ]*auto\.master" | head -n1); cat "$(awk '\''$1 == "/home" { print $2 }'\'' "$master")"'

summary
