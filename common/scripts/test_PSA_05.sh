#!/usr/bin/env bash
source /root/psa_test_lib.sh
require_root

if [[ "$(hostname -s)" == "vmpsateam09-02" ]]; then
  PGPASS="/run/secrets/rendered/psa-local.pgpass"

  section "1. PostgreSQL service and sockets"
  check "postgresql active" systemctl is-active --quiet postgresql
  show "PostgreSQL version" psql -V
  show "Listening socket (5432)" ss -tlnp 'sport = :5432'

  section "2. Local authentication and privileges (read-only)"
  check_fail "Passwordless login rejected (postgres)" \
    env PGPASSFILE=/dev/null psql -w -h 127.0.0.1 -U postgres -d postgres -c 'SELECT 1'
  check "psa_local has full privileges on psa_local" \
    bash -c "PGPASSFILE=$PGPASS psql -At -h 127.0.0.1 -U psa_local -d psa_local -c \"SELECT has_database_privilege('psa_local', 'psa_local', 'CREATE, TEMP') AND has_schema_privilege('psa_local', 'public', 'CREATE');\" | grep -qx t"
  check_fail "psa_local denied on psa_remote" \
    env PGPASSFILE="$PGPASS" psql -w -h 127.0.0.1 -U psa_local -d psa_remote -c 'SELECT 1'
  check_fail "psa_remote denied from localhost" \
    env PGPASSFILE=/dev/null psql -w -h 127.0.0.1 -U psa_remote -d psa_remote -c 'SELECT 1'
  check "psa_reader has read-only privileges across databases" \
    bash -c "PGPASSFILE=$PGPASS psql -At -h 127.0.0.1 -U psa_reader -d psa_local -c \"SELECT pg_has_role('psa_reader', 'pg_read_all_data', 'USAGE') AND NOT has_database_privilege('psa_reader', 'psa_local', 'CREATE') AND NOT has_database_privilege('psa_reader', 'psa_local', 'TEMP') AND NOT has_schema_privilege('psa_reader', 'public', 'CREATE');\" | grep -qx t && PGPASSFILE=$PGPASS psql -At -h 127.0.0.1 -U psa_reader -d psa_remote -c 'SELECT 1' | grep -qx 1"

  section "3. Backup timer and logs"
  check "postgres-backup timer active" systemctl is-active --quiet postgres-backup.timer
  show "Backup schedule" systemctl list-timers postgres-backup.timer --no-pager
  show "Backups in /mnt/raid/backup/postgresql" ls -la /mnt/raid/backup/postgresql
  show "Last backup log" journalctl -u postgres-backup.service -n 15 --no-pager
else
  PGPASS="/run/secrets/rendered/psa-remote.pgpass"

  section "1. Remote database access from VM 01 (read-only)"
  check "psa_remote has full privileges on psa_remote" \
    bash -c "PGPASSFILE=$PGPASS psql -At -h 192.168.9.2 -U psa_remote -d psa_remote -c \"SELECT has_database_privilege('psa_remote', 'psa_remote', 'CREATE, TEMP') AND has_schema_privilege('psa_remote', 'public', 'CREATE');\" | grep -qx t"
  check_fail "psa_remote denied on psa_local" \
    env PGPASSFILE="$PGPASS" psql -w -h 192.168.9.2 -U psa_remote -d psa_local -c 'SELECT 1'
  check_fail "psa_local denied from VM 01" \
    env PGPASSFILE=/dev/null psql -w -h 192.168.9.2 -U psa_local -d psa_local -c 'SELECT 1'
  check_fail "psa_reader denied from VM 01" \
    env PGPASSFILE=/dev/null psql -w -h 192.168.9.2 -U psa_reader -d psa_local -c 'SELECT 1'
  check_fail "postgres denied from VM 01" \
    env PGPASSFILE=/dev/null psql -w -h 192.168.9.2 -U postgres -d postgres -c 'SELECT 1'
fi

summary
