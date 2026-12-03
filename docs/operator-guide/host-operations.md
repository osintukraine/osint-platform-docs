# Host Operations

Things that run on the VM outside Docker, versioned in `infrastructure/host/` of the platform repository. They are
systemd **user** timers of the user that runs the rootless Docker daemon. Copy the units to
`~/.config/systemd/user/`, then `systemctl --user daemon-reload` and `systemctl --user enable --now <name>.timer`.

| Script | Timer | When | Purpose |
|---|---|---|---|
| `stack-check.sh` | `stack-check` | every minute, and by hand | Whole-stack check |
| `backup.sh` | `backup` | 03:00 UTC nightly | Encrypted disaster-recovery backup to the Storage Box |
| `restore.sh test` | `backup-restore-test` | Sunday 06:00 UTC | Restores the latest backup into a throwaway Postgres |
| `watchdog-processor.sh` | `watchdog-processor` | every 15 min | Restarts stalled processor workers |
| `image-scan.sh` | `image-scan` | Monday | Trivy scan of running images |

## Stack check

`stack-check.sh` checks the stack, not a single service: no container unhealthy, restarting or without a network; no
orphan `docker-proxy` (in rootless Docker it holds a port and blocks a recreate); the Storage Box readable on the host
and inside every container that still mounts it; and, through Caddy as a browser would, a sentinel file served from the
box through media-gateway (`X-Media-Source: media-gateway`), `/api/health` and the frontend. Exit code 1 when anything
fails.

**Run it before and after any operation that touches containers, mounts or the host** (deploy, recreate, Docker
restart, prune, mount change) and do not call the operation done until it passes. `scripts/deploy.sh` runs it at the
end and fails the deploy when it fails.

```bash
infrastructure/host/stack-check.sh
cat data/node-exporter-textfile/stack_check.prom     # last result
```

Metrics `osint_stack_check{check}` feed the alerts `StackCheckFailing` and `StackCheckStale`
(`ContainerUnhealthy` comes from the container metric).

!!! note "Why it exists"
    On 2026-11-25 a Storage Box remount left Caddy with a dead mount: every post image was broken for about 25 hours
    and a worker crash-looped 1,034 times, while each container still reported healthy. A container that started
    before a host remount keeps the dead mount: recreate it.

## Backups

`backup.sh` runs nightly at 03:00 UTC and backs up the database (`pg_dump` and roles), `.env` and credentials,
Telegram sessions, CrowdSec keys, the Caddy, CrowdSec, Grafana, ntfy and Valkey volumes, `data/entities` and
`data/geonames`. Each part is encrypted with `age` to two recipients: the owner's key (the private half is kept off the
VM and decrypts after a VM loss) and the VM's own key (used by the restore test). Files go by `rsync` over SSH to
`backup/osint-platform/daily/<date>/` on the Storage Box and are checked with the box's `sha256`; the day is published
only when every part succeeded. 7 nightly backups are kept, plus Sunday nights for 5 weeks.

**Media is not in the backup**: it already lives on the box.

```bash
systemctl --user start backup.service          # run now
journalctl --user -u backup -n 30
systemctl --user list-timers backup.timer backup-restore-test.timer
```

`restore.sh test` (Sunday 06:00 UTC) verifies checksums, decrypts every archive, restores schema and data into a
throwaway Postgres and compares row counts with the `MANIFEST`.

Alerts: `DatabaseBackupStale`, `DatabaseBackupFailed`, `BackupRestoreTestStale`, `BackupRestoreTestFailed`
(metrics `osint_backup_*`).

To rebuild the platform on a new machine from the box alone, follow `infrastructure/host/RECOVERY.md` in the platform
repository. You need the owner's private age key and access to the repository. Details of what is stored:
[Backup & Restore](backup-restore.md).

!!! warning "Telegram DR JSON backups are separate"
    The Telegram channel-state JSON backups ([Telegram Disaster Recovery](telegram-disaster-recovery.md)) are not part
    of `backup.sh`.

## 2026-12-10: MinIO and sshfs retirement

Scheduled and approved by the owner for Thursday 2026-12-10:

- MinIO (local `data/minio`, about 4.5 GB, not on the box) is retired. It held 565 media objects from February 2026,
  already exported to the box on 2026-12-03.
- sshfs is removed from media-sync and enrichment-maintenance, then from the host. Media already goes through the
  media-gateway over SFTP, so the `MEDIA_SYNC_MODE=filesystem` rollback ends with it.

Before and after, run `stack-check.sh`. Until then, `MINIO_*` variables stay required in `.env` because compose still
defines the `minio` service and the `/minio-storage` route.
