{
  config,
  lib,
  ...
}: let
  participants = {
    u_mverho = {
      uid = 10000;
      openssh.authorizedKeys.keys = ["ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIIgTXg1vlQHqmXrLMMTaBQDOX1fsSZIRQ2bSkFSvwePF go76dep@psa.in.tum.de"];
    };
    u_rzeitt = {
      uid = 10001;
      openssh.authorizedKeys.keys = ["ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIIFL7wTyasJrntnwrFomWbMUf8Jm/66RWlKa5ysZkDLW"];
    };
    u_hkrebs = {
      uid = 10002;
      openssh.authorizedKeys.keys = ["ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIFKygI5jH8V35uxaT/uRcEBJN2coyzDbf8awrVUegUU5 helenkrebs@MacBook-Air-von-Helen.local"];
    };
    u_jreins = {
      uid = 10003;
      openssh.authorizedKeys.keys = ["ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIH4lohQS8EWFcPnz8JA9EfFhXEYwH/3ucDyEH6OnkrC0 jonas@nixos-desktop"];
    };
    u_lcario = {
      uid = 10004;
      openssh.authorizedKeys.keys = ["ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIEDObAEdrNpVH9D5acVJdg2lSknsM09ffeKqqsQhW4Ox"];
    };
    u_mjurce = {
      uid = 10005;
      openssh.authorizedKeys.keys = ["ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIF/yYMD3bsYlHGRgevu3oyT/JZyPSSsfUTftZKnAVQm6 go98tuz@tum.de"];
    };
    u_hlee = {
      uid = 10006;
      openssh.authorizedKeys.keys = ["ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIPRd9V/RzJw6FRdgZvU4KDDJEuN2rKpNVSFs4q/1BfbA ge85teg@mytum.de"];
    };
    u_cstefa = {
      uid = 10007;
      openssh.authorizedKeys.keys = ["ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAID9Hlv5Xm4QZ+RU0bJ3PmbSw5GK5zEaDOoq9GURe98ty carol@carol-Latitude-5480"];
    };
    u_ahadda = {
      uid = 10008;
      openssh.authorizedKeys.keys = ["ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIBCvWXrVekRVDCQHLVjSEI4GQfehNuee8DNA8yizwmr/ aminehaddad@MBAIR-102678948888.local"];
    };
    u_aamine = {
      uid = 10009;
      openssh.authorizedKeys.keys = ["ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIAVstioMk/GT/vogMIiQeYXLVSw2mX4shA8xQDQzopd7 u_aamine-psa"];
    };
    u_jrehbe = {
      uid = 10010;
      openssh.authorizedKeys.keys = ["ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIDFBR5pK2IItwn2t/3KZugbcBchSpbyMBIfMb0Mi5cuL julius.rehbein@tum.de"];
    };
    u_tadamc = {
      uid = 10011;
      openssh.authorizedKeys.keys = ["ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIFPIf5z68ATsbOn9kEPuBTAeL+3oKZjmLB2mFLY/Hmwh tim@tim-17Z90Q-G-AA78G"];
    };
    u_rmagul = {
      uid = 10012;
      openssh.authorizedKeys.keys = ["ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIBaeqU5at9QgIAhBxlXZjBhvSg9WdKbBao89r4NwqJvP richard@LAPTOP-DULOAERK"];
    };
    u_mertl = {
      uid = 10013;
      openssh.authorizedKeys.keys = ["ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAILPihIybh9XJQzjRqVq6BNJd8XQVwwnxmwsZBfMBfJYS go79bug@mytum.de"];
    };
    u_lfeuln = {
      uid = 10014;
      openssh.authorizedKeys.keys = ["ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIAhdVtg2TdDN7sjELDYOof3Dk7bTy4tLIrZJUioDYNnt"];
    };
    u_tstaub = {
      uid = 10015;
      openssh.authorizedKeys.keys = ["ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOaoX7FmojjjQk/AqolVsr20m/Uo9DiWQFnV1xD+CBXc"];
    };
    u_breich = {
      uid = 10016;
      extraGroups = ["wheel"];
      hashedPasswordFile = config.sops.secrets."hashed_passwords/basti".path;
      openssh.authorizedKeys.keys = [
        "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIJesDAbM93JVSKtYrk5b5MN/idRU2nIeD5WHDjwFpwGX bastian.reich@eposte.de"
        "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOszEkR9pYaB+Dv6EG6T8rZZWaaeNOoV1k4IanNWwp0+ bastian.reich@eposte.de"
      ];
    };
    u_xoswal = {
      uid = 10017;
      extraGroups = ["wheel"];
      hashedPasswordFile = config.sops.secrets."hashed_passwords/xaver".path;
      openssh.authorizedKeys.keys = [
        "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIMtVH4zdklVJpw2Czvu+bZAmvuwpuzh9dxok9P6oUU/J"
        "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIF5N4yzSh0MIfUAU1whb3ptr00WAXEQtr+kKhiGHu7EN"
      ];
    };
  };
in {
  sops.secrets = {
    "hashed_passwords/xaver".neededForUsers = true;
    "hashed_passwords/basti".neededForUsers = true;
  };

  users.mutableUsers = false;
  users.users =
    {
      root.openssh.authorizedKeys.keys = [
        "ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAABAQC1bL8aC20ERDdJE2NqzIBvs8zXmCbFZ7fh5qXyqGNF7XfdfbsPBfQBSeJoncVfTJRFNYF4E+1Me918QMIpqa9XR4nJYOdOzff1JLYp1Z1X28Dx3//aOir8ziPCvGZShFDXoxLp6MNFIiEpI/IEW9OqxLhKj6YWVEDwK1ons7+pXnPM6Nd9lPd2UeqWWRpuuf9sa2AimQ1ZBJlnp7xHFTxvxdWMkTu6aH0j+aTT1w1+UDN2laS4nsmAJOO2KjeZq6xpbdmj9cjuxBJtM3Dsoq4ZJGdzez7XYhvCTQoQFl/5G0+4FBZeAgL/4ov12flGijZIIaXvmMBkLZRYg3E2m1Rp Praktikum Systemadministration"
      ];
    }
    // lib.mapAttrs (_: user:
      {
        isNormalUser = true;
        # Home directories are mounted from the fileserver via autofs.
        createHome = false;
      }
      // user)
    participants;
}
