# Module: design

Serves a site's design files from one folder and gives the pages that use them a strict Content-Security-Policy: scripts
and styles only from this site, no inline code, no remote file of any kind. The look itself (the stylesheets, the scripts)
lives in the site's own repository; this module is only the host's half.

| | |
|---|---|
| **Needs from core** | Caddy, the push-in publisher |
| **Exposes** | `GET /assets/qb/*` (the design files), and a policy for the page paths you list in the snippet |
| **Files** | `Caddyfile.snippet` |

## How it works

1. Push the design folder to `/srv/site/assets/qb/` with `core/publish/push.sh`.
2. Edit the three path lists in the snippet to the pages you publish: `@design_static` for pages with no script,
   `@design_app` for pages with a script that fetches this site's own files.
3. Change the policy and the pages in the same deploy. A page that still has inline style or script is blocked by this
   policy, and a page with a per-path policy that outlives its page is a known trap (web-host#1): remove the old path
   headers when you add this module.

## The policy, and why each part

| Directive | Value | Why |
|---|---|---|
| `default-src` | `'none'` | nothing is allowed unless a line below allows it |
| `script-src` | `'self'` (app pages only) | external files from this site, no `'unsafe-inline'`; the static pages have no script at all |
| `style-src` | `'self'` | the stylesheets are files; no `'unsafe-inline'` |
| `img-src` | `'self'`, plus `data:` on app pages | pictures from this site; `data:` only for the library's form-control icons |
| `connect-src` | `'self'` (app pages only) | the live panel fetches this site's own JSON |
| `base-uri`, `form-action`, `frame-ancestors` | `'none'` | no `<base>`, no form posts, no framing |

Not allowed anywhere: `'unsafe-inline'`, `'unsafe-eval'`, any other host, `font-src` (the design uses system fonts; add
`font-src 'self'` only if you add font files), `object-src`, `media-src`.

## Check it

```sh
curl -sI https://<site>/assets/qb/qb-theme.css      # 200, text/css
curl -sI https://<site>/archive.html | grep -i content-security-policy
```

Then open each page with the developer console open: no policy error, no request to another host.

## Remove

Delete the snippet, then `/srv/site/assets/qb/`.
