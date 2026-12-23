#!/usr/bin/env bash
source /root/psa_test_lib.sh
require_root

DOMAIN="psa-team9.cit.tum.de"

section "1. Websites (HTTP & HTTPS)"
for entry in \
  "vmpsateam09-02.${DOMAIN}|Website 1" \
  "web2.${DOMAIN}|Website 2" \
  "web3.${DOMAIN}|Website 3"; do
  host="${entry%%|*}"
  want="${entry#*|}"
  check "HTTP  $host" bash -c "curl -fsS http://$host/ | grep -q '$want'"
  check "HTTPS $host" bash -c "curl -fsSk https://$host/ | grep -q '$want'"
done

section "2. User homepage & CGI"
check "Static /~u_breich/" bash -c "curl -fsSk https://vmpsateam09-02.${DOMAIN}/~u_breich/ | grep -q ."
check "CGI /~u_breich/cgi-bin/whoami.sh runs as u_breich" \
  bash -c "[[ \"\$(curl -fsSk https://vmpsateam09-02.${DOMAIN}/~u_breich/cgi-bin/whoami.sh)\" == 'u_breich' ]]"

if [[ "$(hostname -s)" == "vmpsateam09-02" ]]; then
  section "3. Service, TLS & logs"
  check "nginx active" systemctl is-active --quiet nginx
  show "Listening sockets" ss -tlnp 'sport = :80 or sport = :443'
  show "TLS certificate" openssl x509 -in /var/lib/psa-web/server.crt -noout -subject -dates -ext subjectAltName

  curl -sk "https://vmpsateam09-02.${DOMAIN}/_psa_test_404" >/dev/null || true
  show "Access log (no IP)" tail -n 3 /var/log/nginx/access.log
  show "Error log (full IP)" tail -n 3 /var/log/nginx/error.log
  show "Logrotate config" grep -A 11 '/var/log/nginx/' \
    "$(systemctl cat logrotate.service | grep -oE '/nix/store/[^[:space:]]+logrotate\.conf' | head -n 1)"
fi

summary
