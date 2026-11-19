_: {
  imports = [
    ./networking.nix
    ./services/database-client.nix
    ./services/dhcp-server.nix
    ./services/dns-server.nix
  ];

  networking.hostName = "vmpsateam09-01";

  fileSystems."/" = {
    device = "/dev/disk/by-uuid/0cdf521e-8c02-4d3d-8bc0-ebf992401b22";
    fsType = "ext4";
  };

  system.stateVersion = "26.11";
}
