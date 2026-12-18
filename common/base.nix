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
