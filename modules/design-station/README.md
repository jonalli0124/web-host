# Module: design-station (go-live stage 2: the crew station)

Gives the crew station (`/station` and `/station/*`) a strict Content-Security-Policy: scripts and styles only from this
site, no inline code, no `data:` images, no fonts, no remote file. It replaces the station's old looser rule
(`'unsafe-inline'` for script and style, `data:` images, `font-src 'self'`). The page itself (its design files, no inline
code) lives in the site's own repository; this module is only the host's half.

Stage 1 is [`modules/design/`](../design/) (the root page). The two do not overlap and roll back separately.

| | |
|---|---|
| **Needs from core** | Caddy; the core `header ?Content-Security-Policy` default, so a module's own policy wins |
| **Exposes** | a policy for `/station` and `/station/*` (hidden files are a 404) |
| **Files** | `Caddyfile.snippet` (shared site root) and `Caddyfile.docroot.snippet` (own station docroot) |

## The policy

`default-src 'none'; script-src 'self'; style-src 'self'; img-src 'self'; connect-src 'self'; base-uri 'none'; form-action 'none'; frame-ancestors 'none'`

| Directive | Why |
|---|---|
| `default-src 'none'` | nothing is allowed unless a line below allows it |
| `script-src 'self'` | the station's scripts are files in its own folder; no `'unsafe-inline'` |
| `style-src 'self'` | its stylesheets are files; no `'unsafe-inline'` (the page sets styles through the CSSOM, which this allows) |
| `img-src 'self'` | the logo, the sprite sheet and the meter card are files. No `data:`: nothing on the page uses one |
| `connect-src 'self'` | the page fetches its own `data/*.json` |
| `base-uri`, `form-action`, `frame-ancestors` | none: no `<base>`, no form posts, no framing |

Gone from the old rule: `'unsafe-inline'` (script and style), `data:` and `font-src` (the page uses system fonts). The
station's design files are in its own folder, `/station/qb/`, published by the same push as the page, and this handle
serves them: **there is no separate assets route and nothing to add before the page** (stage 1 needed one for
`/assets/qb/`; this stage does not). No `Cache-Control` is set here: the station keeps whatever it has today.

## Two layouts

- **Shared site root (`Caddyfile.snippet`):** the station lives at `<root>/station` inside the site root.
- **Own docroot (`Caddyfile.docroot.snippet`):** the station lives in its own directory (`<station-root>`), served by
  `handle_path /station/*` with `root * <station-root>` plus `redir /station /station/ 308`. If your live Caddyfile
  already has that `handle_path /station/*` block, replace only its `Content-Security-Policy` value (keeping its `root`,
  `@hidden` 404 guard, and `Cache-Control`) rather than adding a duplicate block.

## Deploy (the HA session runs this; nothing here deploys itself)

Order: the **page** first (it works under the old and the new policy), the **policy** second. The reverse order cannot
happen by accident here, because the new policy only exists once step 2 installs it. The home repository's
`docs/qb-go-live-stage2.md` has the workbench half (the page); this is the host half. `<site>` is the public name;
`<root>` is the `root` your live Caddyfile names (e.g. `/srv/public`); `<station-root>` is the station's own folder
when it does not sit under `<root>/station`.

Run the commands below **on the web host**, as the account that can `sudo`. Each block says where it runs.

### 0. Back up and capture (web host)

Each block runs in a subshell, so a failure stops the block and never closes your SSH session. A copy that fails or is
interrupted (HUP, INT or TERM, as an SSH drop sends) deletes what it half-made. A backup counts as complete only when
`diff -r` proved the copy identical and a marker file was written **after** that: `~/caddy.bak-stage2.ok` and
`~/station.prev.ok`, both outside the folders they vouch for (a marker inside `<root>` would be public). A backup with no
marker, or a Caddy backup with a `Caddyfile` but no `modules/`, is refused, here and in the rollbacks. A copy killed hard
(SIGKILL, power) leaves a folder with no marker, which the block refuses. Set `STATION_DIR` to `<root>/station` (or
`<station-root>` for the own-docroot layout) first (the block stops if it is unset).

```sh
# web host
STATION_DIR=/srv/public/station   # <root>/station, or <station-root> for the own-docroot layout
(
STATION_DIR="${STATION_DIR:?set STATION_DIR to <root>/station or <station-root>}"
ok_caddy() { [ -f "$1/Caddyfile" ] && [ -d "$1/modules" ]; }
ok_old() { [ -f "$1/index.html" ] && ! grep -q 'qb/qb-station.css' "$1/index.html"; }
if [ -e /etc/caddy.bak-stage2 ]; then
  if [ -f "$HOME/caddy.bak-stage2.ok" ] && ok_caddy /etc/caddy.bak-stage2; then echo "caddy backup exists and is verified, keeping it: check its date (ls -ld --time-style=full-iso /etc/caddy.bak-stage2)"
  else echo "/etc/caddy.bak-stage2 has no verified marker, or holds no Caddyfile or no modules/: sudo rm -rf it and ~/caddy.bak-stage2.ok, then run this block again"; exit 1; fi
else
  ok_caddy /etc/caddy || { echo "/etc/caddy holds no Caddyfile or no modules/ (create modules/ with sudo mkdir first): stop"; exit 1; }
  rm -f "$HOME/caddy.bak-stage2.ok"
  trap 'sudo rm -rf /etc/caddy.bak-stage2 "$HOME/caddy.bak-stage2.ok"; echo "interrupted, partial caddy copy removed: stop"; exit 1' HUP INT TERM
  if sudo cp -aT /etc/caddy /etc/caddy.bak-stage2 && ok_caddy /etc/caddy.bak-stage2 && sudo diff -rq /etc/caddy /etc/caddy.bak-stage2 && touch "$HOME/caddy.bak-stage2.ok"; then echo "caddy backup ok"   # -T never nests
  else sudo rm -rf /etc/caddy.bak-stage2 "$HOME/caddy.bak-stage2.ok"; echo "caddy backup FAILED, partial copy removed: stop"; exit 1; fi
  trap - HUP INT TERM
fi
# the served station, kept OUTSIDE <root> and <station-root> (a copy inside either would be public). Only the OLD station is backed up.
if [ -e "$HOME/station.prev" ]; then
  if [ -f "$HOME/station.prev.ok" ] && ok_old "$HOME/station.prev"; then echo "station.prev is verified (marker present): keeping it"
  else echo "station.prev has no verified marker, or is not the old station: rm -rf it and ~/station.prev.ok, then run this block again"; exit 1; fi
else
  ok_old "$STATION_DIR" || { echo "$STATION_DIR is not the old station (no index.html, or already the new page): stop"; exit 1; }
  rm -f "$HOME/station.prev.ok"
  trap 'rm -rf "$HOME/station.prev" "$HOME/station.prev.ok"; echo "interrupted, partial station copy removed: stop"; exit 1' HUP INT TERM
  if mkdir -p "$HOME/station.prev" && cp -a "$STATION_DIR/." "$HOME/station.prev/" && ok_old "$HOME/station.prev" && diff -rq "$STATION_DIR" "$HOME/station.prev" && touch "$HOME/station.prev.ok"; then echo "station backup ok"
  else rm -rf "$HOME/station.prev" "$HOME/station.prev.ok"; echo "station backup FAILED, partial copy removed: stop"; exit 1; fi
  trap - HUP INT TERM
fi
)
```

Take the pre-change header capture (a file, to diff against later). It keeps **every** header of the station's paths,
so a lost non-CSP header shows in the diff. Do this **before** the page push, and never `curl` an asset URL that does
not exist yet (so `/station/qb/*` is not in the capture): Cloudflare caches a 404 (use `?x=1` on a probe if you must):

```sh
# any machine that can reach <site> (the web host works)
cat > ~/hdr.sh <<'EOS'
# every response header except the ones that change on each request (expires: Cloudflare may add it)
for p in / /index.html /edition.html /trivia.html /facts.html /psychopath.html /archive.html /banner.json /assets/qb/direction.css /station /station/ /station/index.html /station/data/public.json /nonexistent; do
  echo "== $p"; curl -sI "https://<site>$p" | tr -d '\r' | grep -viE '^(date|age|etag|last-modified|expires|content-length|cf-ray|cf-cache-status|server-timing|report-to|nel|alt-svc|set-cookie):' | sort
done
# /station/.env: status line only. The old station rule's headers (cache-control, x-robots-tag) also covered it; the module
# leaves hidden paths to the core 404, whose headers legitimately differ, so comparing its headers is a false alarm.
echo "== /station/.env (status only)"; curl -sI "https://<site>/station/.env" | head -1 | tr -d '\r'
EOS
bash ~/hdr.sh > ~/hdr-before.txt; grep -c . ~/hdr-before.txt
```

### 1. The page goes first (workbench)

Follow the home repository's `docs/qb-go-live-stage2.md` (merge, the refresh publishes within five minutes). Then, back
on the web host, confirm the page is up under the **old** policy before touching Caddy:

```sh
curl -s https://<site>/station/index.html | grep -c 'qb/qb-station.css'    # 1: the new page is live
curl -s https://<site>/station/index.html | grep -ci '<style\|<script>\| style=\| on[a-z]*='   # 0
```

### 2. The policy (web host): one edit, one reload

a. Copy `Caddyfile.snippet` to `/etc/caddy/modules/design-station.caddy` (the core's `import` line reads
   `/etc/caddy/modules/*.caddy`; if the live Caddyfile has **no** such `import` line, stage 1's module is not installed
   either: add `import /etc/caddy/modules/*.caddy` inside the site block, before the final `file_server`).

b. **In the same edit, find and delete the old station rule:**

```sh
sudo grep -n "station" /etc/caddy/Caddyfile /etc/caddy/modules/*.caddy
sudo caddy adapt --config /etc/caddy/Caddyfile --adapter caddyfile | grep -n "unsafe-inline"
```

| Hit | Action |
|---|---|
| a matcher naming `/station` or `/station/*` and the `handle`/`route`/`header` that sets a policy with `'unsafe-inline'` | **delete the matcher and its block**, but first list every header it sets (`sudo caddy adapt --config /etc/caddy/Caddyfile --adapter caddyfile`, or read the block) and copy each one that is **not** the policy (a `Cache-Control`, an `X-Robots-Tag`, anything) into the module's `handle`, next to the `header Content-Security-Policy` line. The snippet sets only the policy; the station keeps its other headers only if you copy them |
| the core default `header ?Content-Security-Policy ...` | keep: it is the default for every other path |
| `modules/design.caddy` (stage 1), `modules/edition`, the archive rule | keep, untouched |
| **a deferred header for the station: one with `defer`, a `>` prefix, or a block that also holds a `-` delete** (Caddy 2.11 defers a `>` header; it is applied last and overrides the module) | **delete it too** (copying its non-CSP headers as above). A missed one leaves exactly one header with the OLD value, which is why step 3 compares the value, not the count |

Do not leave the old rule next to the module, and do not rely on Caddy's block ordering. In scratch runs (Caddy 2.6.2)
an old `handle @station {...}` above the import was overridden by the module, but an old inline `handle /station/* {...}`
**won** over it, so which rule wins depends on how the old one is written. Delete the old rule, then let the step 3 `grep`
(it prints 0 if the old value is still served) catch any you missed. Version note: in Caddy 2.6.2 a `>` header prefix
does not defer; in the live Caddy 2.11 it does, which is why a `>` rule must be deleted too.

**Only the CSP line may change.** Every other header of every `/station*` path must come out of step 3 exactly as it went
in (the policy is the one difference in those blocks). Step 3 gives the command that proves it.

c. Validate, then reload:

```sh
sudo caddy validate --config /etc/caddy/Caddyfile --adapter caddyfile     # must end: Valid configuration
sudo caddy adapt --config /etc/caddy/Caddyfile --adapter caddyfile | grep -c '"/station/\*"'   # at least 1
sudo systemctl reload caddy      # a failed validate means: do not reload
```

### 3. Verify (any machine)

The value, once. The `-i` matters: over HTTPS curl speaks HTTP/2, whose header names are lowercase, so a
case-sensitive `grep -cF` prints 0 on a correct deploy. A stale deferred header also prints 0, because its value is
the old one. Each line must print 1:

```sh
P="default-src 'none'; script-src 'self'; style-src 'self'; img-src 'self'; connect-src 'self'; base-uri 'none'; form-action 'none'; frame-ancestors 'none'"
for u in /station /station/ /station/index.html /station/qb/direction.css /station/data/public.json; do
  echo "$u $(curl -sI "https://<site>$u" | grep -ciF "Content-Security-Policy: $P")"; done
curl -sI https://<site>/station/.env | head -1                      # 404
```

Header diff of every path: only the policy line of the `/station*` blocks may differ.

```sh
bash ~/hdr.sh > ~/hdr-after.txt; diff ~/hdr-before.txt ~/hdr-after.txt
# every changed line that is NOT a policy line (expected: nothing; at most the /station/.env status line, 200 to 404)
diff ~/hdr-before.txt ~/hdr-after.txt | grep '^[<>]' | grep -viF 'content-security-policy'
```

Expected from the first diff: the `== /station`, `== /station/`, `== /station/index.html` and `== /station/data/public.json`
blocks change only in their `content-security-policy:` line, from the old policy to the new one; The `/station/.env` block is its status line only (the module leaves hidden paths to the core 404, so its headers are not compared) and
may change from 200 to 404 if the old rule had no hidden-file guard. Every other block is identical. The second command must
print nothing but that optional status line: a `cache-control:` or any other header on the `<` side (old) with no match
on the `>` side (new) means the old rule's header was lost: copy it into the module's `handle`, reload, and run it again.
If anything else differs, roll back.

Then open `https://<site>/station/` with the console open: no policy error, no request to another host, every tab
opens, the map draws. Check a phone width (no sideways scroll). Once confirmed, keep `~/station.prev` and `~/station.prev.ok` (and the workbench's `~/qb/site.prev`) until the next good week, then delete them.

### 4. Roll back

**Which backup restores what, and where.** `/etc/caddy.bak-stage2` (web host) restores Caddy. The station's files restore
from the workbench's `~/qb/site.prev` (home repository, `docs/qb-go-live-stage2.md`, "Roll back"), which is the normal
path. The web host's `~/station.prev` holds the same old station and is the fallback if the workbench is down.

**The policy only** (the page works under both, so no page change), on the **web host**:

```sh
# web host
(
{ [ -f "$HOME/caddy.bak-stage2.ok" ] && [ -f /etc/caddy.bak-stage2/Caddyfile ] && [ -d /etc/caddy.bak-stage2/modules ]; } || { echo "REFUSED: /etc/caddy.bak-stage2 has no verified marker, or holds no Caddyfile or no modules/"; exit 1; }
sudo rm -f /etc/caddy/modules/design-station.caddy && sudo cp -aT /etc/caddy.bak-stage2 /etc/caddy && sudo caddy validate --config /etc/caddy/Caddyfile --adapter caddyfile && sudo systemctl reload caddy
)
curl -sI https://<site>/station/index.html | grep -i content-security-policy    # must equal the OLD station policy in ~/hdr-before.txt, once
```

The `rm` comes first and in the same line: a copy from the backup never removes a file the backup does not hold, so
without it the new module would stay live next to the restored old rule.

**The page too.** Normal path, on the **workbench**: the home repository's rollback (it stops the timer and any running
refresh, refuses an unverified `site.prev`, and restores `~/qb/site.prev`). Fallback, only if the workbench is down:
on the **web host**, restore `~/station.prev` into the served folder. This is the step that can empty the live station,
so it refuses an unverified copy (no `~/station.prev.ok`); and the workbench's timer must stay off meanwhile or it will
push the new page back. Run it in the SSH session of the **same account that took the backup in step 0** (the one that can
`sudo`, whose `$HOME` holds `~/station.prev`), and set both names by hand, because a new session has neither:

```sh
# web host (same account as step 0; the workbench timer must be stopped first)
STATION_DIR=/srv/public/station   # <root>/station, or <station-root> for the own-docroot layout (as in step 0)
DEPLOY=deploy                     # the account that owns STATION_DIR (the one the workbench's rsync logs in as)
(
STATION_DIR="${STATION_DIR:?set STATION_DIR to <root>/station or <station-root>}"; DEPLOY="${DEPLOY:?set DEPLOY to the account that owns STATION_DIR}"
P="${HOME:?}/station.prev"
{ [ -f "$HOME/station.prev.ok" ] && [ -f "$P/index.html" ] && ! grep -q 'qb/qb-station.css' "$P/index.html"; } || { echo "REFUSED: $P has no verified marker or is not the old station"; exit 1; }
[ -d "$STATION_DIR" ] || { echo "REFUSED: $STATION_DIR is not a directory"; exit 1; }
sudo rsync -rt --delete --chown="$DEPLOY:" --chmod=D755,F644 "$P/" "$STATION_DIR/"
)
```

It runs as root (`sudo`) because the backup sits in the sudo account's home. `--chown` hands the restored files to
`$DEPLOY`, so the workbench's next rsync, which logs in as that account, can replace them.

## Checked

Caddy 2.6.2, a Caddyfile built from `core/Caddyfile.template`'s shape with `modules/design`, a stand-in edition rule and
this module, on `127.0.0.1` with `tls internal`; read with `curl --http2 -I`:

- `/station`, `/station/`, `/station/index.html`, `/station/qb/*` and `/station/data/*` carry exactly the policy above,
  once (`grep -ciF` printed 1 on each); `/station/.env` is 404.
- Header diff against the same layout with the old station rule: only the `/station*` blocks differ. `/`, `/index.html`,
  `/edition.html`, `/banner.json`, `/assets/qb/*` and an unknown path are identical.
- Rollback (remove the module, restore the saved folder, validate, reload) returned the station to the old policy.
- The station page from the home repository was driven in headless Chromium at 1280 and 390 wide under this exact policy:
  no console error, no policy violation, no request to another host (home repository, `check_csp.js`).

The step 0 blocks and the restore block were run as written on scratch folders (a stand-in `sudo`): fresh, kept with the
marker, refused without it, an interrupted copy, a failing `cp`, a Caddy backup without `modules/`, `ROOT` unset.

Not checked: the live Caddyfile (it is on the host), Caddy 2.11 itself (a `>` header defers there, covered by the table
above, not run), the real certificate setup, Cloudflare in front.

## Remove

Delete `/etc/caddy/modules/design-station.caddy` and reload. The station then falls back to the core default policy,
which allows no inline script: the new page needs none, so it still runs.
