# cron-backup-kit

A cron-friendly backup script that archives a directory into `tar.gz`, takes a lock file so overlapping runs skip cleanly, and prunes old archives by count. Configuration lives in a small YAML file; flags override it when you need to.

## Quick start

```sh
cp config/backup.yml ~/.config/cron-backup.yml
bin/cron-backup --config ~/.config/cron-backup.yml
```

Nightly crontab entry:

```cron
15 2 * * * /opt/cron-backup/bin/cron-backup --config /etc/cron-backup.yml >> /var/log/cron-backup.log 2>&1
```

## Flags

| Flag | Default | Meaning |
| --- | --- | --- |
| `-c`, `--config PATH` | `config/backup.yml` | YAML file with `source`, `dest`, `keep` |
| `-s`, `--source DIR` | from config | directory to archive |
| `-d`, `--dest DIR` | from config | where `backup-<stamp>.tar.gz` files go |
| `-k`, `--keep N` | `7` | archives to retain, newest first |
| `-n`, `--dry-run` | off | print the resolved plan and exit |
| `-h`, `--help` | | usage text |

Exit codes: `0` ran or skipped on an active lock, `1` fatal error, `2` bad usage.

## Sample run

```console
$ bin/cron-backup -s /srv/data -d /var/backups/data -k 2
2024-05-02T02:15:00Z created backup-20240502T021500Z.tar.gz
2024-05-02T02:15:01Z pruned backup-20240430T021500Z.tar.gz
```

Config file:

```yaml
source: /srv/data
dest: /var/backups/cron-backup
keep: 7
```

## Locking

The lock is a directory (default `/tmp/cron-backup.lock`) holding the PID of the running job. If that PID is gone, the stale lock is removed and the run continues. Override the location with `BACKUP_LOCK_DIR`.

## Tests

```sh
tests/run-tests.sh
```

The suite checks script syntax, config and schema shape, the dry-run path, archive creation, retention pruning, and lock contention.
