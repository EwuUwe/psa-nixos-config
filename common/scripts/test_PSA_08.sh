#!/usr/bin/env bash
source /root/psa_test_lib.sh
require_root

LDAP_HOST="ldap.psa-team9.cit.tum.de"
NSS_DN="cn=nss,dc=team09,dc=psa,dc=cit,dc=tum,dc=de"
NSS_PW_FILE="/run/secrets/ldap/nss_bind_password"

section "1. LDAP server and LDAPS encryption"
if [[ "$(hostname -s)" == "vmpsateam09-02" ]]; then
  check "OpenLDAP service is active" systemctl is-active --quiet openldap
  show "Listening LDAP sockets (expect only 636, not 389)" ss -tlpn 'sport = :636 or sport = :389'
fi

check "LDAPS TLS handshake succeeds on port 636" \
  bash -c "echo | openssl s_client -connect '${LDAP_HOST}:636' -servername '${LDAP_HOST}' 2>/dev/null | openssl x509 -noout -subject -dates -ext subjectAltName"
check_fail "Plaintext LDAP on port 389 is rejected" \
  ldapsearch -x -H "ldap://${LDAP_HOST}" -o nettimeout=3 -s base dn

section "2. Anonymous bind restrictions"
check "Anonymous bind can search by uid (u_breich)" \
  bash -c "ldapsearch -x -LLL '(uid=u_breich)' | grep '^uid: u_breich$'"
check_fail "Anonymous bind cannot search by mail" \
  bash -c "ldapsearch -x -LLL '(mail=*)' mail | grep -q '^mail:'"
check_fail "Anonymous bind cannot read cn, mail, or userCertificate" \
  bash -c "ldapsearch -x -LLL '(uid=u_breich)' cn mail userCertificate | grep -qE '^(cn|mail|userCertificate)'"

section "3. NSS, PAM, and team users"
check "nslcd service is active" systemctl is-active --quiet nslcd
show "NSS configuration (/etc/nsswitch.conf)" grep -E '^(passwd|group|shadow):' /etc/nsswitch.conf
show "PAM passwd config includes pam_ldap" grep -n ldap /etc/pam.d/passwd
check "NSS resolves LDAP-only participants and team admins" getent passwd u_mverho u_tstaub u_breich u_xoswal
show "Total posixAccount entries in LDAP" \
  bash -c "ldapsearch -x -D '$NSS_DN' -y '$NSS_PW_FILE' -LLL '(objectClass=posixAccount)' uid | grep -c '^uid:'"

section "4. CSV-imported users and X.509 certificates"
show "Sample CSV-imported user (uidNumber >= 20000)" \
  ldapsearch -x -D "$NSS_DN" -y "$NSS_PW_FILE" -LLL -z 1 '(&(objectClass=inetOrgPerson)(uidNumber>=20000))' uid cn sn givenName mail street postalCode l telephoneNumber employeeNumber description
check "Valid X.509 user certificate stored in LDAP" \
  bash -c "ldapsearch -x -D '$NSS_DN' -y '$NSS_PW_FILE' -LLL -o ldif-wrap=no -z 1 '(userCertificate;binary=*)' 'userCertificate;binary' | awk '/^userCertificate;binary:: /{print \$2}' | base64 -d | openssl x509 -inform DER -noout -subject -issuer -dates -ext keyUsage,extendedKeyUsage,subjectAltName"

summary
