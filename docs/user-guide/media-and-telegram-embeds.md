# Why a Post Shows a Telegram Embed

Most posts show their photos and videos from the platform's own archive. Some show the original Telegram post
instead (a box with the post as it appears on t.me). This page explains why and what it means for your work.

## Why it happens

The platform saves the text of a post first and downloads its media afterwards. The reader is told why the media is
not shown:

| What you see | What it means | Will it change? |
|---|---|---|
| Embed, "being archived" | The media is still being downloaded | Yes, usually within minutes; refresh later |
| Embed after a failed download | The download failed and is being retried | Usually yes |
| Embed, "removed from Telegram" | The channel deleted the media before it was archived | No |
| Embed, "no longer stored here" | The archived file is gone from the platform: removed by media retention, or lost and marked as lost | Only if Telegram still has it and the platform re-downloads it |
| Remaining files plus an embed | An album where some files are no longer stored | Same as above |
| An image replaced by an embed while you looked | The file failed to load in your browser, so the page hid it and showed the embed | Reload to retry |

## Private channels

A private channel cannot be embedded. If its media is not archived, the post shows a short note instead of an embed.

## Working with embeds

- The embed is loaded from Telegram in your browser. It needs access to `t.me`, and it shows the post as it is on
  Telegram today, which can differ from what was archived (edited or deleted since).
- The archived **text, entities, translation and tags are always kept**, whatever the media state. Only the media file
  can be missing.
- If you need a piece of media as evidence, save it while it is shown from the archive; an embed cannot be exported.

Operators: see [Media Lanes & Embeds](../operator-guide/media-lanes.md) and
[Lost media and self-healing](../operator-guide/media-operations.md#lost-media-and-self-healing).
