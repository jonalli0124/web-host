# web-host

A small home web server: one box serves static files with Caddy and TLS. It is built from a **core** that every
setup needs and **optional modules** you add one by one. It is cheap to run and easy to keep safe.

## The idea

- **Static files only.** The web host serves files from one folder (`/srv/site`). It runs no application code from
  your home, except an optional module that you choose to add.
- **Push-in publishing.** A trusted box on your LAN copies files *into* the web host. The web host never reaches
  into the LAN: its firewall stops that. If the web host is ever compromised, your LAN is not.
- **One setting: exposure.**
  - `lan-only`: reachable only from your home network. No router changes, no domain needed.
  - `public-behind-cloudflare`: reachable from the internet through a Cloudflare-proxied name. Only Cloudflare can
    reach port 443; your home address stays hidden.

## What is core, what is optional

| Part | Required? | What it is |
|---|---|---|
| [`core/`](core/) | yes | Caddyfile template, firewall template, push-in publisher, health check |
| [`modules/edition/`](modules/edition/) | optional | Shows a [Paperboy](https://github.com/jonalli0124/paperboy) e-ink edition: `/eink/current.png` and an Edition page whose date line follows `index.json` |
| [`modules/edition-archive/`](modules/edition-archive/) | optional | Past editions for 30 days: a page to swipe back through, an add-only upload, an hourly prune on the host |
| [`modules/ticker-feed/`](modules/ticker-feed/) | optional | Serves small JSON or text feeds for a desk ticker or display |
| [`modules/design/`](modules/design/) | optional | Serves self-hosted design files and a strict policy for the root page (stage 1: `/` and `/index.html` only) |
| [`modules/design-station/`](modules/design-station/) | optional | A strict policy for the crew station (`/station/*`), stage 2 of the design go-live |
| [`modules/leaderboard-inbox/`](modules/leaderboard-inbox/) | optional | The one inbound path: a rate-limited score inbox, scored server-side, that never touches the LAN |

Each module's README says what it needs from core and what it exposes. Leave out what you don't use.

## Setup

- At home only: [`docs/setup-lan-only.md`](docs/setup-lan-only.md)
- On the internet, behind Cloudflare: [`docs/setup-public.md`](docs/setup-public.md)

Paperboy doesn't need this repo: it makes its pictures on its own, and this is one way to show them.

## Contributing

Issue first, then a pull request with `Closes #n`. Placeholders only, never real hosts or keys; the push guard
checks. See [`CONTRIBUTING.md`](CONTRIBUTING.md). MIT licence.
