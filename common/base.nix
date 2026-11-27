_: {
  nixpkgs.hostPlatform = "x86_64-linux";

  boot = {
    tmp.useTmpfs = true;
    loader.grub = {
      enable = true;
      device = "/dev/sda";
    };
    supportedFilesystems = ["ntfs"];
  };

  networking.useNetworkd = true;

  # Ignore VirtualBox NAT's DHCP DNS so all queries go through our BIND server.
  networking.interfaces.enp0s3.useDHCP = true;
  systemd.network.networks."40-enp0s3".dhcpV4Config.UseDNS = false;

  time.timeZone = "Europe/Berlin";

  services.openssh = {
    enable = true;
    settings = {
      PermitRootLogin = "prohibit-password";
      PasswordAuthentication = false;
    };
  };

  security.sudo.execWheelOnly = true;
  nix.settings.trusted-users = ["@wheel"];
}
