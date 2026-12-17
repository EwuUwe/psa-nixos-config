{
  config,
  lib,
  pkgs,
  ...
}: let
  isFileserver = config.networking.hostName == "vmpsateam09-02";
  fileserverHost = "192.168.9.2";
  localExportBase = "/mnt/raid/home";

  team9Users = ["u_breich" "u_xoswal"];

  # Remote team NFS mounts from the course wiki (psa-teams.conf).
  # Team 3 (u_lcario, u_mjurce) has not published NFS export details yet.
  remoteHomes = {
    # Team 1
    u_rzeitt = {
      opts = "fstype=nfs,rw,soft,intr,vers=4";
      target = "192.168.1.3:/srv/data/home/u_rzeitt";
    };
    u_mverho = {
      opts = "fstype=nfs,rw,soft,intr,vers=4";
      target = "192.168.1.3:/srv/data/home/u_mverho";
    };

    # Team 2 (uses homedir-<user> export naming)
    u_jreins = {
      opts = "fstype=nfs,rw,soft,intr";
      target = "192.168.2.25:/export/homedir-u_jreins";
    };
    u_hkrebs = {
      opts = "fstype=nfs,rw,soft,intr";
      target = "192.168.2.25:/export/homedir-u_hkrebs";
    };

    # Team 4
    u_hlee = {
      opts = "fstype=nfs,rw,soft,intr";
      target = "192.168.4.2:/srv/raid/home/u_hlee";
    };
    u_cstefa = {
      opts = "fstype=nfs,rw,soft,intr";
      target = "192.168.4.2:/srv/raid/home/u_cstefa";
    };

    # Team 5
    u_aamine = {
      opts = "fstype=nfs,rw,soft,intr,vers=4";
      target = "192.168.5.2:/srv/fileserver/homes/u_aamine";
    };
    u_ahadda = {
      opts = "fstype=nfs,rw,soft,intr,vers=4";
      target = "192.168.5.2:/srv/fileserver/homes/u_ahadda";
    };

    # Team 6
    u_jrehbe = {
      opts = "fstype=nfs,rw,soft,intr";
      target = "192.168.6.4:/srv/fileserver/home/u_jrehbe";
    };
    u_tadamc = {
      opts = "fstype=nfs,rw,soft,intr";
      target = "192.168.6.4:/srv/fileserver/home/u_tadamc";
    };

    # Team 7
    u_mertl = {
      opts = "fstype=nfs,rw,soft,intr";
      target = "192.168.7.5:/srv/raid/home/u_mertl";
    };
    u_rmagul = {
      opts = "fstype=nfs,rw,soft,intr";
      target = "192.168.7.5:/srv/raid/home/u_rmagul";
    };

    # Team 8
    u_lfeuln = {
      opts = "fstype=nfs,rw,soft,intr";
      target = "192.168.8.18:/data/home/u_lfeuln";
    };
    u_tstaub = {
      opts = "fstype=nfs,rw,soft,intr";
      target = "192.168.8.18:/data/home/u_tstaub";
    };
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
in {
  environment.systemPackages = [pkgs.nfs-utils];
  services.rpcbind.enable = true;

  services.autofs = {
    enable = true;
    timeout = 60;
    autoMaster = ''
      /home ${autoHome}
    '';
  };
}
