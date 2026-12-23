#!/usr/bin/env bash
source /root/psa_test_lib.sh
require_root

DNS_SERVER="192.168.9.1"

section "1. DNS server and resolution"
if [[ "$(hostname -s)" == "vmpsateam09-01" ]]; then
  check "BIND service is active" systemctl is-active --quiet bind
  show "Listening DNS sockets (port 53)" ss -tulnp 'sport = :53'
  show "Secondary zone files in /run/named" ls -la /run/named
fi

for name in vmpsateam09-01 vmpsateam09-02 ns router dhcp; do
  check "Forward lookup: ${name}.psa-team9.cit.tum.de" \
    host "${name}.psa-team9.cit.tum.de" "$DNS_SERVER"
done

check "Reverse lookup: 192.168.9.1" host 192.168.9.1 "$DNS_SERVER"
check "Reverse lookup: 192.168.9.2" host 192.168.9.2 "$DNS_SERVER"
check "External forwarding via CIT/ITO: example.org" host example.org "$DNS_SERVER"
show "Active DNS servers (systemd-resolved)" resolvectl dns
check "System resolver resolves team host and external domain" \
  bash -c "host vmpsateam09-01.psa-team9.cit.tum.de && host example.org"

section "2. DNS zone transfers and other teams"
check "AXFR psa-team9.cit.tum.de" \
  bash -c "dig +noall +answer @${DNS_SERVER} psa-team9.cit.tum.de AXFR | grep -E '[[:space:]]IN[[:space:]]+SOA[[:space:]]'"
check "AXFR 9.168.192.in-addr.arpa" \
  bash -c "dig +noall +answer @${DNS_SERVER} 9.168.192.in-addr.arpa AXFR | grep -E '[[:space:]]IN[[:space:]]+SOA[[:space:]]'"

for zone in psa-team1.cit.tum.de psa-team8.cit.tum.de 1.168.192.in-addr.arpa 8.168.192.in-addr.arpa; do
  show "Secondary zone SOA: $zone" dig +noall +answer @"$DNS_SERVER" "$zone" SOA
done

for team in 2 3 4 5 6 7; do
  show "Forwarded zone NS: psa-team${team}.cit.tum.de" \
    dig +time=2 +tries=1 +noall +answer @"$DNS_SERVER" "psa-team${team}.cit.tum.de" NS
done

section "3. DHCP server and client"
if [[ "$(hostname -s)" == "vmpsateam09-01" ]]; then
  check "dnsmasq service is active" systemctl is-active --quiet dnsmasq
  show "Listening DHCP socket (UDP 67)" ss -ulnp 'sport = :67'
  show "Active DHCP leases" cat /var/lib/dnsmasq/dnsmasq.leases
  show "Firewall rules for DNS/DHCP (inbound)" nft list chain inet nixos-fw input-allow
  show "Firewall rules for DHCP replies (outbound)" nft list chain inet assignment output
else
  check "enp0s8 has DHCP address 192.168.9.2/24" \
    bash -c "ip -4 -brief addr show dev enp0s8 | grep -q '192.168.9.2/24'"
  show "DNS and search domain on enp0s8" resolvectl status enp0s8
  show "DHCP-provided routes on enp0s8" ip -4 route show dev enp0s8
fi

summary
