# Module: design (stage 1, root page only)

Serves a site's self-hosted design files and gives the **root page** a strict Content-Security-Policy: scripts and styles
only from this site, no inline code, no remote file of any kind. The look itself (stylesheets, one script, pictures)
lives in the site's own repository; this module is only the host's half.

This is stage 1 of a staged go-live. It covers only `/`, `/index.html` and `/assets/qb/*`. The station and the gallery
are not listed: their page sources have not switched, and a policy that outlives its page blocks it (web-host#1). They
come back as their own changes (see "Later stages").

| | |
|---|---|
| **Needs from core** | Caddy, the push-in publisher; the core `header ?Content-Security-Policy` default and the fix of #8, so a module's own policy wins |
| **Exposes** | `GET /assets/qb/*` (the design files, no dotfiles), and a policy for `/` and `/index.html` |
| **Files** | `Caddyfile.snippet` |

## The policy, and why each part

Only `/` and `/index.html` get it. Every other path keeps the core default or its own module's policy (checked below).

| Directive | Value | Why |
|---|---|---|
| `default-src` | `'none'` | nothing is allowed unless a line below allows it |
| `script-src` | `'self'` | one external file from this site; no `'unsafe-inline'` |
| `style-src` | `'self'` | the stylesheets are files; no `'unsafe-inline'` |
| `img-src` | `'self'` | logo, favicon and the skyline shape are files from this site. No `data:`: the root page has no form control, so the library's `data:` icons are never used |
| `connect-src` | `'self'` | the live panel fetches this site's own `banner.json` |
| `base-uri`, `form-action`, `frame-ancestors` | `'none'` | no `<base>`, no form posts, no framing |

Not allowed: `'unsafe-inline'`, `'unsafe-eval'`, any other host, `font-src` (system fonts), `object-src`, `media-src`.
`/assets/qb/*` keeps the core default policy (harmless for a stylesheet or a picture) and gets `Cache-Control: public,
max-age=300`. A path with a dot segment under `/assets/qb/` is a 404, never a file. The root page gets `no-store`.

## Deploy (the HA session runs this; nothing here deploys itself)

The order matters. The new page is written to work under both the old looser policy and this one, so the page goes
first and the policy second: at no moment is the page blocked. The reverse order (policy first) would block the old page.

0. **Back up** the live Caddy files, and keep the current `index.html` and `feed_server.py`. `<root>` is the live site's
   root, e.g. `/srv/public`; `/srv/site` is only the template's default root, so use the `root` your live Caddyfile names.
   ```sh
   if [ -e /etc/caddy.bak-stage1 ]; then
     echo "backup exists, keeping it: check its date (ls -ld --time-style=full-iso /etc/caddy.bak-stage1)"
   else
     sudo cp -aT /etc/caddy /etc/caddy.bak-stage1 || { echo "backup FAILED, stop"; exit 1; }   # -T never nests; no backup, no deploy
   fi
   cp -an <root>/index.html <root>/index.html.prev          # -n: never overwrite; skip if .prev already exists
   cp -an ~/ticker/feed_server.py ~/ticker/feed_server.py.prev   # on the workbench, before step 2 rewrites it
   ```
   **If `index.html.prev` already exists, leave it:** the home document's step 2 makes it before the page push, and a
   copy made after the page is live would hold the new page. (HA's earlier copy of `feed_server.py` is
   `~/ticker/feed_server.py.bak-2026-12-01-golive1`.) Delete `index.html.prev` once the change is confirmed: the root serves it. Also take a pre-change capture of `/` and the other paths in Verify (`curl -sI`), to compare against.
1. **Push the assets.** Static files no page links yet; harmless. The files are listed by
   `python3 -B projects/queens-bridge-design/root_page.py --list` in the home repository, and
   `root_page.py --copy DIR` writes them. Push `DIR` to `<root>/assets/qb/` with `core/publish/push.sh`.
2. **Switch the page source.** Update `feed_server.py` on the workbench and regenerate `index.html` through the existing
   push (home repository, `docs/qb-go-live-stage1.md`). Check the new page under the OLD policy first: it loads, the
   panel moves.
3. **Switch the policy, in one edit of the live Caddyfile and one reload:**
   a. Add this module: copy `Caddyfile.snippet` to `/etc/caddy/modules/design.caddy` (the core's `import` line already
      reads `/etc/caddy/modules/*.caddy`).
   b. **In the same edit, delete the site's old per-path header and matcher for `/` and `/index.html`** (below).
   c. Validate, then reload (below).
4. **Verify** (below). If anything fails, roll back (below).

### Which existing lines to delete or replace

The core template has no per-path rule for `/`: its `header ?Content-Security-Policy ...` line is the default for every
path and **stays**. The live Caddyfile differs from the template (it is on the host, not in this repository), so find the
old root rule by what it does, not by line number:

```sh
sudo grep -n "unsafe-inline" /etc/caddy/Caddyfile /etc/caddy/modules/*.caddy
sudo caddy adapt --config /etc/caddy/Caddyfile --adapter caddyfile | grep -n "unsafe-inline"
```

Expected hits, and what to do with each:

| Hit | Action |
|---|---|
| the core default `header ?Content-Security-Policy "default-src 'none'; ... style-src 'self' 'unsafe-inline'; ..."` | keep: it is the default for every other path |
| `modules/edition` (`/edition.html`, its script hash, `style-src 'unsafe-inline'`) | keep: unchanged in stage 1 |
| a rule for the station (`/station/*`), with `'unsafe-inline'` for script and style | keep until stage 2 |
| `@archive` and its `header @archive ...` lines (gallery) | keep until stage 3 |
| **a deferred root header: one with `defer`, a `>` prefix, or a block that also holds a `-` delete (it is applied last and overrides the module)** | **delete it too; a missed one leaves exactly one header with the OLD value, so the verify step must check the value equals the table above (the `grep -ciF` line), not count headers** |
| **a matcher naming `/` and/or `/index.html` and the `header` (or `handle`/`route`) that sets a policy with `'unsafe-inline'` for them** | **delete the matcher and its header block** (or the whole `handle` block, if it is one) |

Delete the old root rule entirely rather than leaving it next to the module. If the old rule is a `handle` or `route`
(terminal) and sits above the `import` line, it would match first and the module would never apply: the page would keep
the old policy. If it is a plain site-level `header`, the module's later `handle` still overrides it (tested), but a
policy that outlives its page is the web-host#1 trap, so remove it anyway. Do not touch `header -Server`: keep it a
directive of its own, as in the core, so it cannot override a policy.

### Validate before you reload

```sh
sudo caddy validate --config /etc/caddy/Caddyfile --adapter caddyfile     # must end: Valid configuration
sudo caddy adapt --config /etc/caddy/Caddyfile --adapter caddyfile | grep -c '"/index.html"'   # at least 1
sudo systemctl reload caddy      # a failed validate means: do not reload
```

### Verify

```sh
curl -sI https://<site>/                       | grep -iE '^HTTP|content-security-policy|cache-control'
curl -sI https://<site>/index.html             | grep -iE '^HTTP|content-security-policy'
curl -sI https://<site>/assets/qb/qb-theme.css | grep -iE '^HTTP|content-type|cache-control'   # 200, text/css
curl -sI https://<site>/assets/qb/.env         | head -1                                       # 404
curl -s  https://<site>/ | grep -ci '<style\|<script>\| style=\| on[a-z]*='                      # 0
for p in /edition.html /trivia.html /facts.html /psychopath.html /archive.html /station/index.html /banner.json; do
  echo "$p"; curl -sI "https://<site>$p" | grep -iE '^HTTP|content-security-policy'; done        # same as before the change
```

Expected for `/` and `/index.html`: one `Content-Security-Policy` header whose value is exactly the table's policy (a
count of headers is not enough: a stale deferred header leaves one header with the old value), and
`Cache-Control: no-store, max-age=0`. This must print 1. The `-i` matters: over HTTPS curl speaks HTTP/2, whose header names are lowercase, so a
case-sensitive `grep -cF` prints 0 on a correct deploy (`curl --http1.1` would also work). A stale deferred header still
prints 0 with `-i`, because its value is the old one:

```sh
curl -sI https://<site>/ | grep -ciF "Content-Security-Policy: default-src 'none'; script-src 'self'; style-src 'self'; img-src 'self'; connect-src 'self'; base-uri 'none'; form-action 'none'; frame-ancestors 'none'"
```

The other paths must show the same policies they showed in your pre-change
capture (take one before step 3). Then open `https://<site>/` with the developer console open: no policy error, no
request to another host, and the quote moves; within 30 seconds `banner.json` refreshes (Network tab).

### Roll back

The page works under both policies, so rolling back the policy needs no page change:

```sh
sudo rm -f /etc/caddy/modules/design.caddy            # the new policy is not in the backup, so remove it first
sudo cp -aT /etc/caddy.bak-stage1 /etc/caddy           # then restore the old Caddyfile and modules
sudo caddy validate --config /etc/caddy/Caddyfile --adapter caddyfile && sudo systemctl reload caddy
curl -sI https://<site>/ | grep -i content-security-policy   # must equal the OLD root policy in your pre-change capture, once
```

The `rm` comes first because a copy from the backup never removes a file the backup does not hold: without it the
new module stays live next to the restored old rule, and the module wins.

To roll back the page as well, do both of these: restore `<root>/index.html.prev` as `index.html`, and put the previous
`feed_server.py` back on the workbench (`cp -a ~/ticker/feed_server.py.prev ~/ticker/feed_server.py`, then restart the
feed service and regenerate through the existing push). The second is needed because the workbench would otherwise
rebuild `index.html` from the new source and overwrite the restored file.
Assets in `<root>/assets/qb/` can stay: no old page links them.

## Later stages (each its own change)

- **Station:** when `crew-station/web/index.html` has switched (no inline `style=`, the two stylesheet links, the two
  scripts), add `/station/*` to an `@design_app` path list with this same policy (plus `data:` in `img-src` only if the
  page needs it) and delete the station's old header in the same edit.
- **Gallery:** only after the host-side page check for generated archive pages is widened. A static policy
  (`style-src 'self'; img-src 'self'`, no script) for `/archive.html` and `/eink/archive/*.html`; the archive pictures
  (`.jpg`, `.png` under `/eink/archive/`) need a route too (the edition module answers 404 for them): read how the
  live host serves them before changing anything.

## Checked (stage 1)

`caddy validate` (2.6.2) on a Caddyfile built from `core/Caddyfile.template` with the design, edition and ticker-feed
modules: "Valid configuration". Run with Caddy and read with `curl -I`: `/` and `/index.html` get the policy above and
`no-store`; `/assets/qb/a.css` is 200 with the core default policy and `max-age=300`; `/assets/qb/.env` and
`/assets/qb/.hid/f.css` are 404; `/edition.html` keeps its hash policy; `/banner.json`, `/station/index.html` and
`/trivia.html` are unchanged. The real root page and its assets were then loaded through that Caddy in headless
Chromium at 1280 and 390 wide: no console error, no request to another host, no overflow, the panel updated from
`banner.json`. The rollback block was run in the same Caddy on a scratch copy of the layout: `/` went from the new policy back to the old
one. A stale root `header` with `defer` was run too: it overrides the module (one header, the old value). A stale site-level `header` for `/` placed before the `import` is overridden by the module (tested), a
`handle` there would shadow it (reasoned from Caddy's first-match rule for `handle`, not run).

Not checked: the live Caddyfile (it is on the host); the real certificate setup (`tls internal` removed in the test);
Cloudflare in front.

## Remove

Delete `/etc/caddy/modules/design.caddy`, reload, then `<root>/assets/qb/`. The root page then falls back to the
core default policy, which allows inline style but not inline script: the new page's script is a file, so it still runs.
