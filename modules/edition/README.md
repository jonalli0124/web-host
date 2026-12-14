# Module: edition

Shows a [Paperboy](https://github.com/jonalli0124/paperboy) e-ink edition on the web host: the latest picture and
a small page whose EDITION line (date and time, format, inspiration) follows `index.json`. Paperboy doesn't need
this module; it is one way to show its output.

| | |
|---|---|
| **Needs from core** | Caddy, the push-in publisher |
| **Exposes** | `GET /eink/current.png`, `GET /eink/index.json`, `GET /edition.html`. Everything else under `/eink/` and `/edition-links.html` directly are 404 |
| **Files** | `edition.html` (the page), `Caddyfile.snippet` (routes and headers) |

## How it works

1. Paperboy writes its newest picture (1200 x 1600 PNG) and, optionally, `index.json`:
   `{"time": "<ISO 8601 with offset>", "format": "...", "inspiration": "..."}`.
2. Your LAN box pushes them in with `core/publish/push.sh <folder-with-current.png-and-index.json> eink`, and
   `edition.html` once with `push.sh` to the site root. Push often (every few minutes); unchanged files cost nothing.
3. The page re-reads `index.json` every 2 minutes and when the tab comes back (at most once every 10 seconds, ignoring
   stale replies). A failed or empty read keeps the line it already shows. The picture's ETag goes on its URL, so a new
   edition is never served from a cache.
4. The page follows the browser's light or dark preference while keeping a dark bezel around the 3:4 e-ink artwork.

## Optional links under the picture

To show a site-wide row of links below the edition without editing `edition.html` (and without changing its script hash),
place plain HTML anchors in `/srv/site/edition-links.html`:

```html
<a href="archive.html">Past editions</a>
<a href="trivia.html">Daily trivia</a>
```

`edition.html` guards the block with `fileExists` and reads it with Caddy's `readFile` (never `include`, so template
actions inside the links file are never executed). When `edition-links.html` is absent, nothing is rendered and no error
is raised. Direct HTTP requests to `/edition-links.html` return 404. Updating `edition.html` leaves your local
`edition-links.html` untouched.

## Script hash

The page pins its script by a `sha256` hash, in its own `<meta>` Content-Security-Policy and in the header that
`Caddyfile.snippet` sends (the two are the same value). If you edit the script, compute the LF hash and put the result
in both places, in the same commit:

```sh
python3 -c "import re,hashlib,base64,sys;s=open(sys.argv[1],encoding='utf-8').read().replace('\r\n','\n');b=re.search(r'<script>(.*?)</script>',s,re.S).group(1);print('sha256-'+base64.b64encode(hashlib.sha256(b.encode('utf-8')).digest()).decode())" edition.html
```

## Remove

Delete the snippet from Caddy, then `/srv/site/edition.html`, `/srv/site/edition-links.html` (if used), and `/srv/site/eink/`.
