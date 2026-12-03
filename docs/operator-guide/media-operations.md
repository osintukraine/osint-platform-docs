# Media Gateway, Retention and Lost Media

Runbook for the parts of media storage that need an operator: the `media-gateway` container, media retention, and
files that are missing from the Storage Box. Background and design:
[Media Storage Architecture](../developer-guide/media-storage.md); box setup: [Hetzner Storage](hetzner-storage.md).

## Media gateway

`media-gateway` (image `rclone/rclone:1.76.0`) is the only container that talks to the Storage Box for media.

- Serves the box folder `MEDIA_GATEWAY_ROOT` (default `osint-platform/osint-media`) over HTTP on `:8080`, read-only,
  to Caddy (tier 2 of `/media/*`).
- Remote control (rc) on `:5572`, protected by `MEDIA_GATEWAY_RC_PASS`: media-sync writes and deletes files on the
  box through it (`operations/copyfile`, `stat`, `deletefile`) and calls `vfs/forget`.
- Metrics on `:9091`. No port is published: the container is reachable on the backend network only.
- Starts with the `auth` profile, together with Caddy. It fails to start when `HETZNER_HOST`, `HETZNER_USER`,
  `HETZNER_SSH_KEY` or `MEDIA_GATEWAY_RC_PASS` is missing from `.env`.

| Setting | Default | Meaning |
|---|---|---|
| `MEDIA_GATEWAY_CACHE_SIZE` | `50G` | VFS cache on the `media_gateway_cache` volume; files stay up to 720 h |
| `MEDIA_GATEWAY_ROOT` | `osint-platform/osint-media` | Folder on the box that is served and written |
| `--dir-cache-time` | 1 h (in `docker-compose.yml`) | Directory listings are cached for an hour |

The box host key is checked against `~/.ssh/known_hosts` of the deploy user (mounted read-only). Connect to the box
once by hand (`ssh -p 23 <box-user>@<box-user>.your-storagebox.de`) before the first start so the key is there.

### Day-to-day

```bash
docker compose ps media-gateway
docker compose logs --tail 50 media-gateway
docker compose restart media-gateway        # safe: the cache is a volume, uploads retry
infrastructure/host/stack-check.sh          # before and after, see Host Operations
```

| Symptom | Cause and fix |
|---|---|
| Images 502 for media that is not in the local buffer | The gateway container is down. `docker compose up -d media-gateway`; alert `MediaGatewayDown` |
| A just-synced file returns 404 for up to an hour | The gateway's directory cache. media-sync calls `vfs/forget` after each file; if `MediaGatewayForgetFailing` fires, check `MEDIA_GATEWAY_RC_PASS` is the same in both containers and restart the gateway |
| A header check shows old results after a fix | Media is sent with `Cache-Control: public, max-age=31536000, immutable`, so browsers and Cloudflare keep it a year. Add a cache-busting query when testing, for example `?cb=<unix time>` |
| First view of an old image takes 2-3 s | Normal: first read over SFTP. Cached reads take about 0.3 s |
| `media:sync:failed` grows | Sync retries a job 3 times, then parks it; the buffer copy stays and is still served. Fix the cause, then `requeue-failed` ([Media Repair](media-repair.md)) |

Check which tier served a file with the `X-Media-Source` response header: `local-buffer` or `media-gateway`.

### Rollback until 2026-12-10

`MEDIA_SYNC_MODE=gateway` is the compose default. Until the sshfs host mount is removed (2026-12-10), setting
`MEDIA_SYNC_MODE=filesystem` in `.env` and recreating media-sync writes through that mount instead. Use it only if
the gateway cannot write; reads still go through the gateway. Never use the mount as a first choice: it drops.

## Media retention

Media retention removes old media files from the box and keeps the post (the reader gets the Telegram embed). It runs
as a daily pass of media-sync at `media_retention_hour_utc` (03:00 UTC). Full reference:
`docs/operations/MEDIA_RETENTION.md` in the platform repository.

**It is in `dry_run` mode in production**: it selects files and writes a report (table `media_retention_runs` and a CSV
under the buffer's `media-retention/` folder) but removes nothing.

| Admin setting | Default | Meaning |
|---|---|---|
| `media_retention_mode` | `off` | `off`, `dry_run` (report only) or `delete` |
| `media_retention_max_age_days` | 365 | Remove files whose newest post is older than this (`0` = no age rule) |
| `media_retention_min_age_days` | 180 | Floor for the budget rule |
| `media_storage_budget_gb` | 0 (off) | When set and exceeded, remove the oldest files older than the minimum age |
| `media_retention_max_files_per_run` | 2000 | Cap per daily pass |
| `media_retention_require_telegram_check` | true | The account that follows the channel confirms the post still carries the media |

**Always kept:** private channels, posts in events or validated clusters, high-importance posts, human-reviewed,
bookmarked or commented posts, media already gone from Telegram, and channels no account follows.

In `delete` mode the post becomes `expired`, its links move to `message_media_expired`, and the file is deleted on
the box through the gateway.

!!! warning "Do not delete media by hand"
    Never remove files on the box or in the gateway cache with `rclone`, `rm` or `mc` to free space. It bypasses the
    database and the protected classes, and leaves rows pointing at nothing. Change the settings above instead
    (`scripts/admin-config.sh`, audit-logged).

### Capacity (2026-12-03)

New media arrives at about 340-410 GB a week (about 20 TB a year). The box is 10 TB and holds about 5.7 TB of media,
so at this rate it is full around February 2027. A 365-day window does not fit 10 TB. Choose one of: a budget (about
5-6 months kept), a smaller intake, or a bigger box. This is an owner decision and is still open.

Before switching to `delete`, make sure `content_backfill` skips posts older than the retention age; otherwise its media
backfill would download again what retention removed.

## Lost media and self-healing

A synced `media_files` row can point at a file that is not on the box. The 2026-12-03 inventory (a listing of the box
compared with the table) found 8,210 such rows, almost all first stored in February 2026:

| Outcome | Rows |
|---|---|
| Recovered from the local MinIO | 563 |
| Recovered from MinIO-format folders on the box | 4 |
| Marked lost with `repair mark-lost` (2,155 posts `expired`, 2,147 `partial`) | 7,629 |

Readers of the marked posts get the Telegram embed ([analyst view](../user-guide/media-and-telegram-embeds.md)).

Self-healing:

1. `content_backfill` (enrichment-telegram) re-downloads from Telegram the media of a post that has a media type and no
   linked file.
2. `reconcile_healed_media` then removes the `expired` link and sets the post `archived` (or `partial`).

To find and mark lost files yourself, use the dry-run-first commands in [Media Repair](media-repair.md)
(`mark-lost`, `buffer-reconcile`). Bulk `--apply` runs are done by the owner.

## Monitoring

See [Monitoring](monitoring.md#media-storage-signals) for the metrics and alerts.
