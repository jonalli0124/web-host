# Module: edition

Shows a [Paperboy](https://github.com/jonalli0124/paperboy) e-ink edition on the web host: the latest picture and
a small page whose EDITION line (date and time, format, inspiration) follows `index.json`. Paperboy doesn't need
this module; it is one way to show its output.

| | |
|---|---|
| **Needs from core** | Caddy, the push-in publisher |
| **Exposes** | `GET /eink/current.png`, `GET /eink/index.json`, `GET /edition.html`. Everything else under `/eink/` is 404 |
| **Files** | `edition.html` (the page), `Caddyfile.snippet` (routes and headers) |

## How it works

1. Paperboy writes its newest picture (1200 x 1600 PNG) and, optionally, `index.json`:
   `{"time": "<ISO 8601 with offset>", "format": "...", "inspiration": "..."}`.
2. Your LAN box pushes them in with `core/publish/push.sh <folder-with-current.png-and-index.json> eink`, and
   `edition.html` once with `push.sh` to the site root. Push often (every few minutes); unchanged files cost nothing.
3. The page re-reads `index.json` every 2 minutes and when the tab comes back. A failed read keeps the line it has.
   The picture's ETag goes on its URL, so a new edition is never served from a cache.

The page pins its script by a `sha256` hash, in its own `<meta>` Content-Security-Policy and in the header that `Caddyfile.snippet` sends (the two are the same value). If you edit the script, run this and put the result in both places, in the same commit:

```sh
python3 -c "import re,hashlib,base64,sys;s=open(sys.argv[1]).read();b=re.search(r'<script>(.*?)</script>',s,re.S).group(1);print('sha256-'+base64.b64encode(hashlib.sha256(b.encode()).digest()).decode())" edition.html
```

## Remove

Delete the snippet from Caddy, then `/srv/site/edition.html` and `/srv/site/eink/`.
