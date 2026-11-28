# Module: leaderboard-inbox

The one place where the internet can send something **in**: a tiny score inbox for a web game. It is the only part
of web-host that runs code, so it is fenced in tightly.

| | |
|---|---|
| **Needs from core** | Caddy (it proxies two paths), the firewall (no LAN access) |
| **Exposes** | `POST /api/score` (body up to 1 KB) and `GET /api/leaderboard` (cached 10 s). Every other `/api/*` is 404 |
| **Files** | `Caddyfile.snippet`, `scoreboard.service.example` |

## Rules it keeps

- **Scored server-side.** The client sends what happened (for example the answers and the game's seed); the server
  works out the score. A client-sent score is never trusted.
- **Rate limited** per address and overall; names come from a fixed generated list or are length- and
  character-limited.
- **Never touches the LAN.** It listens on `127.0.0.1` only, has no outbound network, and the web host's firewall
  drops anything toward `<lan-cidr>` anyway.
- **Small and disposable.** State is one small file or SQLite database; losing it loses only the leaderboard.
- In public mode, Caddy accepts the API only from Cloudflare's ranges (the core firewall already does this for 443).

## Bring your own server

Any small HTTP server works if it follows the rules above: it reads `POST /api/score`, validates and scores, stores
the result, and answers `GET /api/leaderboard` with JSON. Run it under the systemd sandbox in
`scoreboard.service.example`.

## Remove

`systemctl disable --now scoreboard`, delete the snippet and the state directory.
