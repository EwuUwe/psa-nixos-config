{pkgs, ...}: {
  # Tools used by the test scripts that are not part of the base system.
  environment.systemPackages = with pkgs; [
    bind.dnsutils
    curl
    nmap
    openssl
  ];

  systemd.tmpfiles.rules = [
    "L+ /root/psa_test_lib.sh - - - - ${./scripts/lib.sh}"
    "L+ /root/test_PSA_02.sh - - - - ${./scripts/test_PSA_02.sh}"
    "L+ /root/test_PSA_03.sh - - - - ${./scripts/test_PSA_03.sh}"
    "L+ /root/test_PSA_04.sh - - - - ${./scripts/test_PSA_04.sh}"
    "L+ /root/test_PSA_05.sh - - - - ${./scripts/test_PSA_05.sh}"
    "L+ /root/test_PSA_06.sh - - - - ${./scripts/test_PSA_06.sh}"
    "L+ /root/test_PSA_07.sh - - - - ${./scripts/test_PSA_07.sh}"
    "L+ /root/test_PSA_08.sh - - - - ${./scripts/test_PSA_08.sh}"
  ];
}
