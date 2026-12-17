{
  lib,
  pkgs,
  ...
}: let
  teamNetworks = lib.range 1 9 |> map (team: "192.168.${toString team}.0/24");
  transitNetworks = lib.range 1 8 |> map (team: "192.168.9${toString team}.0/24");
  nfsNetworks = teamNetworks ++ transitNetworks;

  nfsExportOpts = "(rw,sync,no_subtree_check,root_squash)";
  nfsExportLine = path: "${path} " + lib.concatMapStringsSep " " (net: "${net}${nfsExportOpts}") nfsNetworks;

  raidMount = "/mnt/raid";
  teamUsers = ["u_breich" "u_xoswal"];
in {
  environment.systemPackages = with pkgs; [
    cifs-utils
    nfs-utils
    rsync
  ];

  # Base directory layout on the fileserver filesystem.
  systemd.tmpfiles.rules =
    [
      "d ${raidMount} 0755 root root -"
      "d ${raidMount}/home 0755 root root -"
      "d ${raidMount}/www 0755 root root -"
      "d ${raidMount}/postgresql 0700 postgres postgres -"
      "d ${raidMount}/backup 0755 root root -"
      "d ${raidMount}/backup/postgresql 0700 postgres postgres -"
      "d ${raidMount}/vaultwarden 0700 vaultwarden vaultwarden -"
    ]
    ++ map (user: "d ${raidMount}/home/${user} 0700 ${user} wheel -") teamUsers;

  # NFS server restricted to team and transit networks.
  services.nfs.server = {
    enable = true;
    statdPort = 4000;
    lockdPort = 4001;
    mountdPort = 4002;
    exports = ''
      ${nfsExportLine "${raidMount}/home"}
    '';
  };

  # SMB/CIFS server with mandatory username/password authentication.
  # Note: Set Samba passwords per user on VM 2 via `sudo smbpasswd -a <user>`.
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

  # Allow NFS only from team and transit networks.
  networking.firewall.extraInputRules = ''
    ip saddr { ${lib.concatStringsSep ", " nfsNetworks} } tcp dport { 111, 2049, 4000, 4001, 4002 } accept
    ip saddr { ${lib.concatStringsSep ", " nfsNetworks} } udp dport { 111, 2049, 4000, 4001, 4002 } accept
  '';
}
