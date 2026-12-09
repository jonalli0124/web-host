# Module: ticker-feed

Serves small feeds (JSON or text) for a desk ticker, an e-ink frame or any display that polls: for example
`banner.json`, `trivia.txt`, `facts.txt`, and optional companion files like `trivia-yesterday.txt` or `names.json`.
The web host only serves the files; a job on your LAN box makes them and pushes them in.

| | |
|---|---|
| **Needs from core** | Caddy, the push-in publisher |
| **Exposes** | `GET /<feed-files>` you list in the snippet, with short caching (dotfiles excluded) |
| **Files** | `Caddyfile.snippet` |

## How it works

1. A job on the LAN box writes the feed files (keep each small, a few KB).
2. It runs `core/publish/push.sh <feed-folder>` after each update. rsync only sends what changed.
3. Devices poll `https://<site>/banner.json` and so on. `max-age` keeps polling cheap; ETags make repeat requests
   a `304`.

Feeds are public in public mode. Put nothing personal in them.

## Remove

Delete the snippet and the files from `/srv/site`.
