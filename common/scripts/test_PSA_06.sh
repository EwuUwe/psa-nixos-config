#!/usr/bin/env bash
source /root/psa_test_lib.sh
require_root

HOST="vault.psa-team9.cit.tum.de"

section "1. Vaultwarden reachability (DNS, HTTP redirect, HTTPS)"
check "DNS CNAME ${HOST}" host "$HOST"
check "HTTP ${HOST} redirects to HTTPS" \
  bash -c "curl -sSI http://${HOST}/ | grep -qi '^location: https://'"
check "HTTPS ${HOST}/alive responds" \
  bash -c "curl -fsSk https://${HOST}/alive | grep -q ."
check "HTTPS ${HOST}/ serves web vault" \
  bash -c "curl -fsSk https://${HOST}/ | grep -qi vaultwarden"

if [[ "$(hostname -s)" == "vmpsateam09-02" ]]; then
  section "2. Service, socket and staff README"
  check "vaultwarden active" systemctl is-active --quiet vaultwarden
  check "nginx active" systemctl is-active --quiet nginx
  show "Vaultwarden local socket (8222)" ss -tlnp 'sport = :8222'
  check "/root/README exists and is root-only" \
    bash -c "test -f /root/README && [[ \"\$(stat -c '%U:%a' /root/README)\" =~ ^root:(400|600)$ ]]"
  show "Recent vaultwarden log" journalctl -u vaultwarden.service -n 10 --no-pager
fi

summary
