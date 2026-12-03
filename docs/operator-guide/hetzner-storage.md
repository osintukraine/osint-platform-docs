# Hetzner Storage Box (Media Storage)

The platform keeps all archived media on a Hetzner Storage Box owned by the operator. A local buffer on the VM
disk holds recent files, and the `media-gateway` container reads and writes the box over SFTP. Production uses
**one box** (10 TB, about EUR 20 a month).

!!! note "What changed"
    Until 2026-12 media went through an sshfs mount of the box and, before that, through MinIO. sshfs drops under
    load and after remounts, so media no longer uses it. The old multi-box design (several boxes, load balancing) is
    retired: growing storage means a bigger box, an owner decision (see [capacity](media-operations.md#capacity-2026-12-03)).

## Architecture

```mermaid
flowchart LR
    TG[Telegram] --> ML[media lane] --> BUF[(local buffer<br/>data/media-buffer)]
    BUF -->|media:sync:pending| MS[media-sync]
    MS -->|rc: copyfile, stat, deletefile, vfs/forget| GW[media-gateway<br/>rclone, SFTP]
    GW <-->|SFTP, port 23| BOX[(Storage Box)]
    BR[Browser] --> CD[Caddy /media/*]
    CD -->|tier 1| BUF
    CD -->|tier 2| GW
```

1. The media lane downloads a post's media into the buffer and queues a sync job.
2. media-sync asks the gateway to copy the file to the box, checks size and checksum, then marks the file synced and
   deletes the buffer copy.
3. Caddy serves `/media/*` from the buffer first and from the gateway for everything already on the box.

Layout on the box:

| Path | Content |
|---|---|
| `osint-platform/osint-media/media/ab/cd/<sha256>.<ext>` | Archived media, content-addressed; a video's poster frame sits next to it as `<sha256>.poster.jpg` |
| `backup/osint-platform/` | Nightly encrypted backups (see [Host Operations](host-operations.md)) |

## Setup

1. Order a Storage Box, enable SSH support in Hetzner Robot and add the deploy user's public SSH key to the box.
2. Connect once by hand so the host key is in `known_hosts` (the gateway verifies it):
   ```bash
   ssh -p 23 <box-user>@<box-user>.your-storagebox.de ls
   ```
3. Set the variables in `.env` (reference: `.env.example`). Compose refuses to start without the four required ones.

| Variable | Default | Meaning |
|---|---|---|
| `HETZNER_HOST` | required | `<box-user>.your-storagebox.de` |
| `HETZNER_USER` | required | Box user name |
| `HETZNER_PORT` | `23` | SFTP port of Storage Boxes |
| `HETZNER_SSH_KEY` | required | Path of the private key on the host (mounted read-only into the gateway) |
| `MEDIA_GATEWAY_RC_PASS` | required | Password for the gateway's remote-control API; use a long random value |
| `MEDIA_GATEWAY_ROOT` | `osint-platform/osint-media` | Folder on the box that holds the media |
| `MEDIA_GATEWAY_CACHE_SIZE` | `50G` | Size of the gateway's local read cache |
| `MEDIA_BUFFER_PATH` | `./data/media-buffer` | Local buffer; put it on SSD |
| `MEDIA_SYNC_MODE` | `gateway` | `gateway` (default); `filesystem` is the rollback through the sshfs mount until 2026-12-10; `minio` is legacy |

4. Start the stack with `./scripts/deploy.sh` (never hand-run `docker compose build` or `restart`) and verify:
   ```bash
   docker compose ps media-gateway media-sync
   infrastructure/host/stack-check.sh
   ```
   `media_sync_last_success_timestamp_seconds` should keep moving and the `media:sync:pending` queue should drain.

## Operating

- Gateway restarts, cache, 502s, directory cache, rollback: [Media Gateway, Retention & Lost Media](media-operations.md).
- Failed or stuck syncs, lost files: [Media Repair Tool](media-repair.md).
- Caddy routing and the `X-Media-Source` header: [Caddy](caddy.md).
- Metrics and alerts: [Monitoring](monitoring.md#media-storage-signals).

## Legacy host mount (removed after 2026-12-10)

The host still mounts the box with sshfs (systemd mount and automount units) for three things only: the
`MEDIA_SYNC_MODE=filesystem` rollback, the media-sync repair tool and enrichment-maintenance (perceptual hashes).
It is not in the media path, and it is removed together with MinIO on 2026-12-10. Do not build anything new on it,
and run [`stack-check.sh`](host-operations.md#stack-check) around any change to it. A container that started before a
remount keeps a dead mount and must be recreated.

## Security

- Use a dedicated SSH key for the box, readable only by the deploy user, and never commit it.
- The gateway has no published port and serves read-only over HTTP; only media-sync can write, through the rc API
  password.
- Do not put the box host name or user in documentation, commits or tickets.

## Related

- [Media Storage Architecture](../developer-guide/media-storage.md)
- [Media Lanes & Embeds](media-lanes.md)
- [Backup & Restore](backup-restore.md)
