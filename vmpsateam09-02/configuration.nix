_: {
  imports = [
    ./networking.nix
    ./services/database.nix
    ./services/fileserver.nix
    ./services/ldap-server.nix
    ./services/vaultwarden.nix
    ./services/webserver.nix
  ];

  networking.hostName = "vmpsateam09-02";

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

  fileSystems."/" = {
    device = "/dev/disk/by-uuid/6f2bceb5-7e60-4aa3-8235-b6ad5c20032c";
    fsType = "ext4";
  };

  system.stateVersion = "26.11";
}
