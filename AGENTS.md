# AGENTS.md

## What this is

A small static web host: a Caddy core plus optional modules, published by push-in copies from a trusted LAN box.
This repo is public and generic: it describes no real house.

## Commands

- Guard before every push: `python3 guard/push_guard.py --repo . --remote origin` (exit 0 is clean).
- Hook check: `git config core.hooksPath hooks && python3 guard/selftest.py --check-hook --repo . --remote origin`.
- Shell syntax: `sh -n core/publish/push.sh core/health/check.sh`.
- Caddyfile syntax (where Caddy is installed): `caddy validate --config core/Caddyfile.template --adapter caddyfile`
  after you fill in the placeholders.

## Layout

- `core/`: `Caddyfile.template`, `firewall/` (nftables and Proxmox templates), `publish/` (push-in publisher and
  the forced-command key line), `health/check.sh`.
- `modules/<name>/`: one optional module each, with a README that states what it needs and exposes.
- `docs/`: the two setup guides.
- `guard/`, `hooks/`: the push guard (MIT, from fatherdoctor/whole_home_agent) and its pre-push hook.

## Rules

- Open an issue first, then make a pull request whose description says `Closes #n`. Later work stays open with the
  `backlog` label.
- Every pull request is reviewed by an agent run that did not write it. Each finding is fixed, or declined in
  writing in the pull request.
- Merge by squash. Branches are deleted on merge.
- Placeholders only: `<site>`, `<lan-host>`, `<web-host>`, `<lan-cidr>`, `<web-host-ip>`, `<publisher-ip>`. No real
  address, IP, hostname, domain, MAC, person's name, token, certificate or photo.
- Keep it lean: few files, no CI beyond the guard, no build step. A new feature is a module, not a core change.
- Commit messages end with a `Co-Authored-By:` line only, never a session link.
- Never push past the guard, and never use `--no-verify`.
- US English. Comments say why, not what.

## Do not touch

- `guard/push_guard.py`, `guard/selftest.py`: upstream files. Update them from the kit, don't edit them here.
- `guard/names.txt`: a private household names list. It is git-ignored and never committed.
