#!/usr/bin/env bash
source /root/psa_test_lib.sh
require_root

case "$(hostname -s)" in
  vmpsateam09-01) sibling=192.168.9.2 ;;
  vmpsateam09-02) sibling=192.168.9.1 ;;
esac

section "1. Network configuration"
show "Addresses" ip -brief address
show "IPv4 routes" ip -4 route show
check "Ping team VM $sibling" ping -c 2 -W 2 "$sibling"

for ip in 192.168.1.1 192.168.2.10 192.168.3.1 192.168.4.2 192.168.5.2 192.168.6.1 192.168.7.3 192.168.8.11; do
  show "Ping other team's DNS server $ip" ping -q -c 1 -W 2 "$ip"
done

section "2.1 Firewall: incoming connections"
show "Allowed incoming ports and ICMP" nft list chain inet nixos-fw input-allow
show "Stateless HTTP(S): incoming packets are not tracked" nft list chain inet assignment prerouting_raw
show "Stateless HTTP(S): replies are not tracked" nft list chain inet assignment output_raw
show "Scan $sibling (expect 22 open, 80/443 open or closed, 12345 filtered)" \
  nmap -Pn -p 22,80,443,12345 "$sibling"

section "2.2 Firewall: outgoing connections"
show "Unrestricted networks (FMI, team and transit subnets)" nft list set inet assignment allowed_networks
show "Outgoing rules" nft list chain inet assignment output
check "Allowed external address: DNS query to 1.1.1.1 (TCP)" dig +tcp +time=3 +tries=1 @1.1.1.1 example.org
check_fail "Other external traffic is rejected: direct HTTPS to 1.1.1.1" \
  curl -sS --noproxy '*' --connect-timeout 3 -o /dev/null https://1.1.1.1/
check "System DNS resolves example.org" host example.org
show "System-wide proxy" printenv http_proxy https_proxy no_proxy
check "Web browsing through the proxy" curl -fsS --max-time 15 -o /dev/null https://example.org/

section "2.3 Firewall: ICMP"
check "Ping external address 1.1.1.1" ping -c 2 -W 2 1.1.1.1

summary
