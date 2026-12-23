{
  config,
  lib,
  ...
}: let
  participants = import ./participants.nix;
  ldapOnlyParticipants = removeAttrs participants ["u_breich" "u_xoswal"];

  localAdmin = name: secretName: {
    isNormalUser = true;
    uid = participants.${name}.uid;
    extraGroups = ["wheel"];
    # Home directories are mounted from the fileserver via autofs.
    createHome = false;
    hashedPasswordFile = config.sops.secrets.${secretName}.path;
    openssh.authorizedKeys.keys = participants.${name}.sshKeys;
  };
in {
  sops.secrets = {
    "hashed_passwords/xaver".neededForUsers = true;
    "hashed_passwords/basti".neededForUsers = true;
  };

  users.mutableUsers = false;

  # Keep team admins as local fallback accounts; all other participants come from LDAP.
  users.users = {
    root.openssh.authorizedKeys.keys = [
      "ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAABAQC1bL8aC20ERDdJE2NqzIBvs8zXmCbFZ7fh5qXyqGNF7XfdfbsPBfQBSeJoncVfTJRFNYF4E+1Me918QMIpqa9XR4nJYOdOzff1JLYp1Z1X28Dx3//aOir8ziPCvGZShFDXoxLp6MNFIiEpI/IEW9OqxLhKj6YWVEDwK1ons7+pXnPM6Nd9lPd2UeqWWRpuuf9sa2AimQ1ZBJlnp7xHFTxvxdWMkTu6aH0j+aTT1w1+UDN2laS4nsmAJOO2KjeZq6xpbdmj9cjuxBJtM3Dsoq4ZJGdzez7XYhvCTQoQFl/5G0+4FBZeAgL/4ov12flGijZIIaXvmMBkLZRYg3E2m1Rp Praktikum Systemadministration"
    ];
    u_breich = localAdmin "u_breich" "hashed_passwords/basti";
    u_xoswal = localAdmin "u_xoswal" "hashed_passwords/xaver";
  };

  # Preserve SSH key login for LDAP-only participants via sshd's /etc/ssh/authorized_keys.d/%u.
  environment.etc = lib.mapAttrs' (name: user:
    lib.nameValuePair "ssh/authorized_keys.d/${name}" {
      mode = "0444";
      text = lib.concatStringsSep "\n" user.sshKeys + "\n";
    })
  ldapOnlyParticipants;
}
