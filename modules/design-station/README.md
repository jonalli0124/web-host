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
| **Files** | `Caddyfile.snippet` |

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

## Deploy (the HA session runs this; nothing here deploys itself)

Order: the **page** first (it works under the old and the new policy), the **policy** second. The reverse order cannot
happen by accident here, because the new policy only exists once step 2 installs it. The home repository's
`docs/qb-go-live-stage2.md` has the workbench half (the page); this is the host half. `<site>` is the public name;
`<root>` is the `root` your live Caddyfile names (e.g. `/srv/public`).

Run the commands below **on the web host**, as the account that can `sudo`. Each block says where it runs.

### 0. Back up and capture (web host)

```sh
if [ -e /etc/caddy.bak-stage2 ]; then
  echo "backup exists, keeping it: check its date (ls -ld --time-style=full-iso /etc/caddy.bak-stage2)"
else
  sudo cp -aT /etc/caddy /etc/caddy.bak-stage2 || { echo "backup FAILED, stop"; exit 1; }   # -T never nests; no backup, no deploy
fi
# the served station, kept OUTSIDE <root> (a copy inside it would be public)
if [ -e ~/station.prev ]; then
  echo "~/station.prev exists, keeping it (it must hold the OLD station: check its date)"
else
  mkdir -p ~/station.prev && cp -an <root>/station/. ~/station.prev/ || { echo "station backup FAILED, stop"; exit 1; }
fi
```

Take the pre-change header capture (a file, to diff against later). Do this **before** the page push, and never `curl`
an asset URL that does not exist yet: Cloudflare caches a 404 (use `?x=1` on a probe if you must):

```sh
cat > ~/hdr.sh <<'EOS'
for p in / /index.html /edition.html /trivia.html /facts.html /psychopath.html /archive.html /banner.json /assets/qb/direction.css /station /station/ /station/index.html /station/data/public.json /station/.env /nonexistent; do
  echo "== $p"; curl -sI "https://<site>$p" | tr -d '\r' | grep -iE '^HTTP|content-security-policy|cache-control|x-robots-tag|location' | sort
done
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
| a matcher naming `/station` or `/station/*` and the `handle`/`route`/`header` that sets a policy with `'unsafe-inline'` | **delete the matcher and its block.** If that block holds another header (for example a `Cache-Control`), copy that line into the snippet's `handle` first |
| the core default `header ?Content-Security-Policy ...` | keep: it is the default for every other path |
| `modules/design.caddy` (stage 1), `modules/edition`, the archive rule | keep, untouched |
| **a deferred header for the station: one with `defer`, a `>` prefix, or a block that also holds a `-` delete** (Caddy 2.11 defers a `>` header; it is applied last and overrides the module) | **delete it too.** A missed one leaves exactly one header with the OLD value, which is why step 3 compares the value, not the count |

Do not leave the old rule next to the module. In a scratch run (Caddy 2.6.2) an old `handle` placed above the `import`
was still overridden by the module, but that is how Caddy orders blocks, not something to rely on: delete it.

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

Header diff of every other path: only the `/station*` blocks may differ.

```sh
bash ~/hdr.sh > ~/hdr-after.txt; diff ~/hdr-before.txt ~/hdr-after.txt
```

Expected: the `== /station`, `== /station/`, `== /station/index.html` and `== /station/data/public.json` blocks change
from the old policy to the new one (and `/station/qb/direction.css` appears if it was a 404 before); `/station/.env` may
change from 200 to 404 if the old rule had no hidden-file guard. Every other block is identical. If one differs, roll back.

Then open `https://<site>/station/` with the console open: no policy error, no request to another host, every tab
opens, the map draws. Check a phone width (no sideways scroll). Once confirmed, keep `~/station.prev` until the next
good week, then delete it.

### 4. Roll back (web host): one command, the page needs no change

The new page works under both policies, so only Caddy rolls back:

```sh
sudo rm -f /etc/caddy/modules/design-station.caddy && sudo cp -aT /etc/caddy.bak-stage2 /etc/caddy && sudo caddy validate --config /etc/caddy/Caddyfile --adapter caddyfile && sudo systemctl reload caddy
curl -sI https://<site>/station/index.html | grep -i content-security-policy    # must equal the OLD station policy in ~/hdr-before.txt, once
```

The `rm` comes first and in the same line: a copy from the backup never removes a file the backup does not hold, so
without it the new module would stay live next to the restored old rule. To roll back the page as well, use the home
repository's rollback (its stage 2 document); the restored files are `~/station.prev` on this host.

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

Not checked: the live Caddyfile (it is on the host), Caddy 2.11 itself (a `>` header defers there, covered by the table
above, not run), the real certificate setup, Cloudflare in front.

## Remove

Delete `/etc/caddy/modules/design-station.caddy` and reload. The station then falls back to the core default policy,
which allows no inline script: the new page needs none, so it still runs.
