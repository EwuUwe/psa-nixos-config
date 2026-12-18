# Aufgabe05 - Datenbanken und Backup

## 1. Datenbankserver

### Software und Grundeinstellungen

Server und Client verwenden PostgreSQL 18.7, die zum Zeitpunkt der Einrichtung aktuellste stabile Version.

In `vmpsateam09-02/services/database.nix` definieren wir das Paket und die Verweise auf die zur Laufzeit bereitgestellten Passwörter:

```nix
postgres = pkgs.postgresql_18;
secret = name: config.sops.placeholder."database/${name}";
adminPassfile = config.sops.templates."psa-admin.pgpass".path;
```

Die Serverkonfiguration aktiviert TCP-Verbindungen und verwendet SCRAM-SHA-256 für die Passwortspeicherung. Schon beim Anlegen des Clusters erhält der Administrator sein Passwort:

```nix
services.postgresql = {
  enable = true;
  package = postgres;
  enableTCPIP = true;
  initialScript = config.sops.templates."psa-database.sql".path;
  settings.password_encryption = "scram-sha-256";
  initdbArgs = ["--pwfile=${config.sops.secrets."database/admin".path}"];
};
```

### Datenbanken und Benutzerrechte

| Benutzer     | Datenbank                      | Erlaubter Zugriff                | Rechte                                      |
| ------------ | ------------------------------ | -------------------------------- | ------------------------------------------- |
| `psa_local`  | `psa_local`                    | nur lokal (`localhost` / Socket) | Vollzugriff (Owner)                         |
| `psa_remote` | `psa_remote`                   | nur von VM 01 (`192.168.9.1`)    | Vollzugriff (Owner)                         |
| `psa_reader` | alle Datenbanken               | nur lokal (`localhost` / Socket) | nur Lesen (`pg_read_all_data`, `BYPASSRLS`) |
| `postgres`   | alle Datenbanken + Replikation | nur lokal (`localhost` / Socket) | Superuser (u. a. für Backup)                |

Die beiden Datenbanken erhalten jeweils einen eigenen Benutzer als Eigentümer. Der zusätzliche Leser erhält `pg_read_all_data`, damit seine Leserechte auch neue Tabellen und Datenbanken erfassen. `BYPASSRLS` sorgt dafür, dass Row-Level-Security diese vollständigen Leserechte nicht einschränkt.

Das SOPS-Template `psa-database.sql` in `vmpsateam09-02/services/database.nix` erzeugt die Einrichtung:

```nix
"psa-database.sql" = {
  owner = "postgres";
  content = ''
    \set ON_ERROR_STOP on
    CREATE ROLE psa_local LOGIN PASSWORD '${secret "local"}';
    CREATE ROLE psa_remote LOGIN PASSWORD '${secret "remote"}';
    CREATE ROLE psa_reader LOGIN PASSWORD '${secret "reader"}' BYPASSRLS;
    GRANT pg_read_all_data TO psa_reader;
    CREATE DATABASE psa_local OWNER psa_local;
    CREATE DATABASE psa_remote OWNER psa_remote;
    REVOKE TEMPORARY ON DATABASE postgres, template1, psa_local, psa_remote FROM PUBLIC;
    GRANT TEMPORARY ON DATABASE psa_local TO psa_local;
    GRANT TEMPORARY ON DATABASE psa_remote TO psa_remote;
  '';
};
```

Wir entziehen `PUBLIC` das Recht auf temporäre Tabellen in den eingerichteten Datenbanken und geben es nur dem jeweiligen Eigentümer zurück. So kann der Leser dort auch keine temporären Tabellen anlegen. Die Beschränkung der Eigentümer auf ihre jeweilige Datenbank erfolgt zusätzlich über die Verbindungsregeln.

`initialScript` wird nur bei der ersten Initialisierung des Clusters ausgeführt. Änderungen an bestehenden Rollen, Passwörtern oder Datenbanken müssen anschließend mit SQL umgesetzt werden.

### Passwörter und erlaubte Verbindungen

Die Passwörter liegen SOPS-verschlüsselt vor. Das Remote-Passwort steht in der gemeinsamen `secrets.yaml`, damit beide VMs darauf zugreifen können; Administrator-, lokale und Leser-Zugangsdaten liegen in `vmpsateam09-02/secrets.yaml`. Die Zuordnung steht in `vmpsateam09-02/services/database.nix`:

```nix
sops.secrets =
  {
    "database/remote" = {};
  }
  // lib.genAttrs ["database/admin" "database/local" "database/reader"] (_: {
    sopsFile = ../secrets.yaml;
    owner = "postgres";
  });
```

SOPS ersetzt die Platzhalter in den Templates erst zur Laufzeit. Das Administrator-Passwort wird für die automatische Einrichtung und das Backup in einer Passwortdatei für libpq bereitgestellt:

```nix
"psa-admin.pgpass" = {
  owner = "postgres";
  content = "127.0.0.1:5432:*:postgres:${secret "admin"}\n";
};
```

Die Option `services.postgresql.authentication` ersetzt mit `lib.mkForce` die NixOS-Standardregeln. Damit gilt auch für Unix-Sockets eine Passwortpflicht. Die Regeln werden der Reihe nach geprüft; alle nicht ausdrücklich erlaubten Verbindungen werden abgewiesen:

```nix
authentication = lib.mkForce ''
  local psa_local psa_local scram-sha-256
  local all psa_reader,postgres scram-sha-256
  host psa_local psa_local 127.0.0.1/32 scram-sha-256
  host psa_local psa_local ::1/128 scram-sha-256
  host all psa_reader,postgres 127.0.0.1/32 scram-sha-256
  host all psa_reader,postgres ::1/128 scram-sha-256
  host psa_remote psa_remote 192.168.9.1/32 scram-sha-256
  host replication postgres 127.0.0.1/32 scram-sha-256
  local all all reject
  host all all all reject
'';
```

`psa_local` darf ausschließlich lokal auf seine eigene Datenbank zugreifen. Für `psa_remote` ist ausschließlich die Verbindung von VM 01 zur eigenen Datenbank erlaubt. `psa_reader` und der vorhandene Administrator `postgres` dürfen nur lokal zugreifen. Die gesonderte `replication`-Regel erlaubt die lokale Verbindung für das physische Backup.

Da die automatische NixOS-Einrichtung ebenfalls ein Passwort benötigt, verwendet ihr Prozess ausdrücklich die lokale TCP-Verbindung und die Administrator-Passwortdatei:

```nix
systemd.services.postgresql-setup.environment = {
  PGHOST = "127.0.0.1";
  PGPASSFILE = adminPassfile;
};
```

### Client auf VM 01 und Firewall

In `vmpsateam09-01/services/database-client.nix` installieren wir den passenden Client und stellen die Zugangsdaten für den Remote-Benutzer bereit. Die Passwortdatei ist nur für root lesbar:

```nix
environment.systemPackages = [pkgs.postgresql_18];
sops.secrets."database/remote" = {};
sops.templates."psa-remote.pgpass".content =
  "192.168.9.2:5432:*:psa_remote:${config.sops.placeholder."database/remote"}\n";
```

Als root auf VM 01 kann die Verbindung damit ohne interaktive Passworteingabe aufgebaut werden:

```sh
PGPASSFILE=/run/secrets/rendered/psa-remote.pgpass psql -h 192.168.9.2 -U psa_remote -d psa_remote
```

Die Firewall des Servers erlaubt PostgreSQL nur von VM 01 zur Team-Adresse von VM 02. Die Freigabe in `vmpsateam09-02/services/database.nix` ergänzt die bestehenden Regeln aus [Aufgabe02](Aufgabe02.md):

```nix
networking.firewall.extraInputRules = ''
  ip saddr 192.168.9.1 ip daddr 192.168.9.2 tcp dport 5432 accept
'';
```

## 2. Backup

### Strategie und Backup-Skript

Wir verwenden tägliche physische Vollsicherungen mit `pg_basebackup`. Damit wird der gesamte Cluster einschließlich neu angelegter Datenbanken und Rollen automatisch erfasst. Jede Sicherung ist ohne eine Kette inkrementeller Backups wiederherstellbar. PostgreSQL bleibt während der Sicherung in Betrieb; die benötigten WAL-Daten werden parallel mitgesichert, um einen konsistenten Stand wiederherstellen zu können.

Für diesen Ansatz sind Replikationsrechte erforderlich. Wir verwenden deshalb den lokal beschränkten Administrator `postgres`; der Benutzer `psa_reader` bleibt auf seine Leserechte beschränkt.

Das Skript `vmpsateam09-02/scripts/backup_PSA_05.sh` schreibt zunächst in ein Verzeichnis mit der Endung `.partial`. Erst nach erfolgreicher Manifestprüfung wird es in den endgültigen Namen umbenannt. Dadurch werden abgebrochene Sicherungen bei der Auswahl und Bereinigung vollständiger Backups nicht berücksichtigt:

```bash
#!/usr/bin/env bash
set -euo pipefail
umask 077

export PGPASSFILE=/run/secrets/rendered/psa-admin.pgpass

backup_root=/var/backup/postgresql
backup_dir="$backup_root/$(date -u +%Y-%m-%dT%H-%M-%SZ)"
partial_dir="$backup_dir.partial"

mkdir -p "$backup_root"
mkdir "$partial_dir"

# Back up every database while PostgreSQL keeps running.
echo "Starting backup: $backup_dir"
pg_basebackup \
  --host=127.0.0.1 \
  --username=postgres \
  --no-password \
  --pgdata="$partial_dir" \
  --format=tar \
  --wal-method=stream \
  --checkpoint=spread \
  --verbose

# Mark the backup complete only after verification succeeds.
pg_verifybackup --no-parse-wal "$partial_dir"
mv -T -- "$partial_dir" "$backup_dir"
echo "Backup completed: $backup_dir"

# Keep seven days of complete backups. Leave failed backups for inspection.
find "$backup_root" -maxdepth 1 -type d \
  -name '20*Z' -mtime +7 -exec rm -r -- {} +
```

`--checkpoint=spread` verteilt die Checkpoint-Arbeit zeitlich, um Lastspitzen zu verringern. Das Tar-Format nimmt auch zusätzliche Tablespaces als eigene Archive auf. `pg_verifybackup` prüft Dateien und Prüfsummen gegen das Manifest; `--no-parse-wal` ist erforderlich, weil dieses Werkzeug WAL-Prüfungen nur für Backups im Plain-Format unterstützt.

### Bereitstellung, Zeitplan und Logs

In `vmpsateam09-02/services/database.nix` wird das Skript mit seinen benötigten Programmen paketiert, damit es unabhängig vom interaktiven Suchpfad des Benutzers ausgeführt werden kann:

```nix
backup = pkgs.writeShellApplication {
  name = "backup_PSA_05.sh";
  runtimeInputs = [postgres pkgs.coreutils pkgs.findutils];
  text = builtins.readFile ../scripts/backup_PSA_05.sh;
};
```

Für den täglichen Lauf um 03:00 Uhr in der Zeitzone `Europe/Berlin` verwenden wir bewusst einen systemd-Timer. Damit lässt sich die Sicherung von PostgreSQL abhängig machen, ihr Status ist über systemd sichtbar und Standardausgabe sowie Fehlerausgabe landen zentral im Journal. Läuft der Dienst noch, startet der Timer keine zweite Instanz.

`startAt` erzeugt den Timer für den zugehörigen Dienst. `requires` und `after` stellen sicher, dass PostgreSQL einschließlich seiner Einrichtung gestartet ist, bevor das Backup beginnt:

```nix
systemd.tmpfiles.rules = ["d /var/backup/postgresql 0700 postgres postgres -"];

systemd.services.postgres-backup = {
  startAt = "*-*-* 03:00:00";
  requires = ["postgresql.target"];
  after = ["postgresql.target"];
  serviceConfig = {
    Type = "oneshot";
    User = "postgres";
    ExecStart = "${backup}/bin/backup_PSA_05.sh";
  };
};
```

Ein manueller Lauf mit denselben Abhängigkeiten, Benutzerrechten und Logs erfolgt mit:

```sh
sudo systemctl start postgres-backup.service
```

Die Ausgaben lassen sich mit `journalctl -u postgres-backup.service` nachträglich prüfen. Fehlgeschlagene Sicherungen behalten außerdem ihre `.partial`-Endung für die Analyse.
