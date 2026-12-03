# Media Storage Architecture

How post media is downloaded, stored, served, kept and recovered. State as of 2026-12-04. Operator runbooks:
[Hetzner Storage](../operator-guide/hetzner-storage.md) and
[Media Gateway, Retention & Lost Media](../operator-guide/media-operations.md).

## Overview

```mermaid
flowchart LR
    TG[Telegram] --> ML[media lane<br/>processor media-worker] --> BUF[(local buffer<br/>MEDIA_BUFFER_PATH)]
    BUF -->|media:sync:pending| MS[media-sync]
    MS -->|rc: copyfile, stat| GW[media-gateway<br/>rclone, SFTP]
    GW <--> BOX[(Storage Box)]
    BR[Browser] --> CD[Caddy /media/*]
    CD -->|tier 1| BUF
    CD -->|tier 2| GW
    CD -->|404 / 5xx| API[API media-redirect]
```

- **Storage Box**: one Hetzner box (10 TB, about EUR 20 a month). Media lives under `osint-platform/osint-media/media/`
  as plain, content-addressed files: `media/{sha[:2]}/{sha[2:4]}/{sha256}.{ext}`, a video's poster frame next to it
  (`{sha256}.poster.jpg`). Backups sit under `backup/osint-platform/` on the same box.
- **No sshfs in the media path.** Media is read and written over SFTP through `media-gateway`. The host still mounts the
  box with sshfs for media-sync's rollback mode, the repair tool and enrichment-maintenance until 2026-12-10.

| Component | Role | Code |
|---|---|---|
| Media lane (`media-worker`) | Downloads media into the buffer, writes `media_files` and `message_media`, queues a sync job | `services/processor/src/media_lane.py`, `shared/python/media_archiver.py` |
| Local buffer | Recent files on the VM disk, served first by Caddy | `MEDIA_BUFFER_PATH` |
| `media-sync` | Pops `media:sync:pending`, uploads through the gateway, marks `synced_at`, removes the buffer copy, runs retention | `services/media-sync/src/worker.py`, `box.py`, `gateway.py`, `retention.py` |
| `media-gateway` | `rclone serve http` of the box over SFTP, read-only, 50 GB VFS cache; rc API for media-sync | `docker-compose.yml`, image `rclone/rclone:1.76.0` |
| Caddy | `/media/*`: tier 1 buffer, tier 2 gateway, fallback to the API | `infrastructure/caddy/Caddyfile.production` |
| API media redirect | Last resort: 404 for a deleted row, else 307 to the legacy MinIO route | `services/api/src/routers/media.py` |
| Frontend | Archived media, otherwise the Telegram embed | `services/frontend-nextjs/components/TelegramEmbed.tsx` |
| MinIO | Legacy; local `data/minio`, not on the box; retired 2026-12-10 | |

## Write path

1. The processor saves the post with `media_status='pending'`. The media lane claims it, downloads into the buffer
   under its hash path (deduplicated by sha256), links `message_media`, sets `archived` and pushes a job to
   `media:sync:pending` (`sha256`, `s3_key`, `local_path`, `storage_box_id`, `file_size`).
2. media-sync calls `operations/copyfile` on the gateway (`SYNC_MODE=gateway`). Source: the buffer file (the gateway
   mounts the buffer read-only at the same path). Destination: the key on the box. rclone checks size and md5/sha1;
   media-sync then `stat`s the key and compares the size.
3. Only then: `synced_at` is set (bytes counted once in `storage_boxes.used_bytes`), a video's poster is copied, the
   gateway's listing of that folder is dropped (`vfs/forget`), and the buffer copy is deleted.
4. On failure a job is retried 3 times and then parked in `media:sync:failed`; the buffer copy stays and tier 1 keeps
   serving it.

The `Box` abstraction in `services/media-sync/src/box.py` hides the destination:

| Item | Purpose |
|---|---|
| `Box` protocol | `size(key)` (None if absent), `put(local, key)` (raises unless the box holds an identical copy), `remove(key)` (missing is not an error) |
| `FsBox` | Writes through a filesystem path (the sshfs mount): the `filesystem` rollback mode |
| `GatewayBox` | Calls the gateway's rc API through `gateway.rc_call` |
| `RcError` | Raised on a non-2xx rc answer |
| `make_box(mode)` / `as_box(...)` | Build the box for `SYNC_MODE`; `as_box` wraps a path or string |

`gateway.forget(s3_key)` calls `vfs/forget` for the key's folder; outcomes are counted in
`media_gateway_forget_total{outcome}`.

**Sync modes.** `MEDIA_SYNC_MODE` in compose (becomes `SYNC_MODE`) defaults to `gateway`. The code's own default is
`filesystem`. `filesystem` is the rollback until 2026-12-10 and `minio` is legacy. `worker.py` defines
`BOX_MODES = ("filesystem", "gateway")`: retention and the box checks run in both box modes.

## Read path

- **Tier 1, buffer**: files not yet synced, and the minute between upload and clean-up. `X-Media-Source: local-buffer`.
- **Tier 2, gateway**: every synced file. `X-Media-Source: media-gateway`. First read about 2-3 s over SFTP, cached
  reads about 0.3 s. `Cache-Control: public, max-age=31536000, immutable`, so tests need a cache-busting query.
- **Directory cache**: the gateway caches listings for 1 h (`--dir-cache-time=1h`); a file written behind its back
  would answer 404, so media-sync calls `vfs/forget` after each write or removal.
- **Fallback**: 404 or 5xx from the gateway goes to `GET /api/media/internal/media-redirect/{hash}`: 404 for a row with
  `deleted_at` set or unknown, else a 307 to the legacy MinIO route. A gateway container that is down gives 502 for
  non-buffered media (`MediaGatewayDown`).
- Caddy redirects the old `/minio-storage/osint-media/media/*` links to `/media/*`.

## Media states and the embed

`messages.media_status`: `pending`, `downloading`, `archived`, `failed`, `unavailable`, `expired`, `partial`.
`expired` means no longer stored (retention, or lost and marked by `repair mark-lost`); `partial` means some files of
an album are gone.

`TelegramEmbed.tsx` decides what the reader sees:

- `needsTelegramEmbed(hasMedia, mediaType, mediaStatus, mediaFailed)` is true when the load failed, when a media post has
  no archived media, or when the status is in `EMBED_STATUSES` (`expired`, `partial`).
- `hideBrokenMedia(onFailed)` is the `onError` handler of an archived `<img>` or video `<source>`: it hides the element
  and reports it, so the post switches to the embed.
- `telegramPostUrl(username, messageId)` builds the `t.me` URL; private channels have no embed.

## Database columns

`storage_boxes` has one production row, `default` (still required; `minio_endpoint` and `minio_port` are legacy).
`media_files` storage columns:

| Column | Meaning |
|---|---|
| `sha256` | Content hash, unique |
| `s3_key` | The file's key on the box (`media/ab/cd/<sha256>.<ext>`) |
| `storage_box_id` | FK to `storage_boxes` |
| `synced_at` | NULL until the file is verified on the box |
| `local_path` | Buffer path until synced |
| `deleted_at`, `retention_state`, `retention_checked_at` | Retention (migration 060); `retention_state`: `check_pending`, `live`, `gone`, `unchecked` |
| `phash_image`, `phash_video` | Perceptual hashes |

## Media retention

`services/media-sync/src/retention.py` runs a daily pass at `media_retention_hour_utc` (03:00 UTC), mode from admin
settings (`runtime_keys.py`); production runs in `dry_run`.

- Out of the window: the newest post using a file is older than `media_retention_max_age_days`, or the oldest files
  once platform media exceeds `media_storage_budget_gb` (never younger than `media_retention_min_age_days`).
- Protected: private channels, posts in events or validated clusters, high importance, human-reviewed, bookmarked or
  commented, gone from Telegram, channels no account follows.
- Before deleting, the Telegram worker of the owning account checks that the newest post still carries its media
  (`retention_state`).
- `media_retention_mode` is `off`, `dry_run` (selection, checks and report) or `delete`. Every pass is a row in
  `media_retention_runs` plus a CSV report (`GET /api/admin/media/retention/report`).
- Removed files get `deleted_at`; their `message_media` links move to `message_media_expired`, the post becomes
  `expired`, the file is deleted on the box through the gateway and the folder is forgotten.
- Before `delete`, `content_backfill` must skip posts older than the retention age, or its media backfill would
  download again what retention removed.

## Lost media and repair

`services/media-sync/src/repair.py` (run as `python -m src.repair`) exposes:

| Command | Module | Purpose |
|---|---|---|
| `requeue-failed` | `repair.py` | `media:sync:failed` back to pending |
| `buffer-reconcile` | `repair.py` | Buffer files that never left: on the box, mark synced; else queue a job |
| `minio-export` | `minio_recovery.py` | MinIO objects missing from the box go to the buffer (sha256 checked) and are synced |
| `unwrap-minio-dirs` | `minio_recovery.py` | A box key that is a MinIO directory becomes the plain file inside it |
| `mark-lost` | `lost_media.py` | Rows absent from the box and the buffer are marked `expired` like retention |

Writing commands take `--apply` and `--expect N` (the dry run's count). The self-healing path is `content_backfill`
(enrichment-telegram: re-downloads from Telegram the media of a post with a media type and no linked file), then
`reconcile_healed_media` (drops the `expired` link and sets the post `archived` or `partial`).

## Legacy still in the code

Multi-box routing (`shared/python/storage/box_selector.py`, `minio_pool.py`, `scripts/generate-minio-services.py`,
`scripts/generate-caddy-storage-routes.py`, the `storage-routes.snippet` Caddy import) is present but unused:
production has one box, and growing storage means a bigger box. MinIO clients are still built by the API (admin
exports), the Telegram DR export and restore scripts, shadow-sync, the listener, the processor, enrichment and
media-sync's `minio` mode; which of these are live is mapped before the 2026-12-10 retirement.

## History

- Until 2026-04: MinIO (S3) in front of per-box storage, with an API redirect per box.
- 2026-04: `SYNC_MODE=filesystem`, media-sync copying through the host's sshfs mount; Caddy tier 2 read the mount. A
  remount on 2026-11-25 left the mount dead inside containers and every post image was broken for about 25 h.
- 2026-12-01 to 04: stack-check with auto-remount; media-gateway; Caddy off the mount; MinIO-era recovery; lost media
  get the embed.
- 2026-12-10 (scheduled): MinIO retired; sshfs removed from media-sync and enrichment-maintenance, then from the host.

## Related

- [Media-Sync service](services/media-sync.md)
- [Rate Limiting](rate-limiting.md)
- [Hetzner Storage](../operator-guide/hetzner-storage.md)
