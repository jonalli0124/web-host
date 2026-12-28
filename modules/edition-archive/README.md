# Module: edition-archive

Past editions of the last 30 days, on a page that a reader swipes back through. The full picture stays 7 days, a
small JPEG 30 days. The upload key can add pictures and replace one file, the index; it cannot delete.

| | |
|---|---|
| **Needs from core** | Caddy, the push-in publisher in `put` mode (`core/publish/put-only.sh`) |
| **Exposes** | `GET /archive.html`, `GET /archive/index.json`, `GET /archive/<id>.png`, `GET /archive/<id>-small.jpg`. Everything else under `/archive/` is 404 |
| **Files** | `archive.html` (the page), `Caddyfile.snippet` (routes and headers), `archive-publish.py` (LAN box), `archive-prune.sh` (web host) |

`<id>` is `YYYY-MM-DD-HHMM-<slot>` in UTC; `<slot>` is `am`, `pm` or an even hour `h00` to `h22`.

## Set up

On the web host:

1. Import `Caddyfile.snippet` into the site block.
2. Make the folder `/srv/site/archive`, owned by the deploy user. `put-only.sh` creates no folders.
3. Add these lines to the names file of the upload key:

   ```
   archive.html
   archive/index.json
   @archive-edition
   ```

   `archive/index.json` is the only file under `archive/` that the key can replace. The other names are add-only.
4. Copy `archive-prune.sh` to `/usr/local/bin/` and run it every hour as the deploy user, for example with cron:

   ```
   17 * * * * /usr/local/bin/archive-prune.sh /srv/site/archive
   ```

On the LAN box, send the page once, then each edition:

```sh
core/publish/push.sh put modules/edition-archive/archive.html archive.html
python3 modules/edition-archive/archive-publish.py --state ~/archive-index.json \
  --png edition.png --small edition-small.jpg --format "poster" --inspiration "an invented example"
```

The publisher needs both pictures; make the small JPEG with the tool that you use for pictures. It uploads the two
pictures and then the index, so the index never names a file that is not there. When an upload fails, the source
copy stays as it was; run the same command again with the same `--time` and identical files. Run one publisher at
a time.

## How it ages

The publisher writes the index and drops entries older than 30 days. The host never reads or writes it. The prune
goes by the date in the file name, never by mtime, and prints each delete: a full picture after 7 days when its
small copy is there (after 30 days also without it), a small copy after 30 days. The page asks for the small copy when an edition is 7 days old or
the screen is narrow, and tries the other size once when a file is gone.

The page pins its script by a `sha256` hash, in its own `<meta>` Content-Security-Policy and in the header that
`Caddyfile.snippet` sends. Change both in the same commit as the script; the test says when they differ:

```sh
python3 -m unittest discover -s modules/edition-archive
```

## Remove

Delete the snippet from Caddy, the cron line, the three lines of the names file, then `/srv/site/archive.html` and
`/srv/site/archive/`.
