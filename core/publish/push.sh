#!/bin/sh
# Push-in publisher. Runs on the trusted LAN box (a cron job or systemd timer), never on the web host.
# Copies a local folder into the web host's /srv/site with rsync over SSH. The key on the web host is limited to
# `rrsync /srv/site` (see authorized_keys.example), so this box can write files there and do nothing else.
#
# Usage: push.sh <local-folder> [subfolder]
#   push.sh ~/site-build            -> /srv/site/
#   push.sh ~/eink-out eink         -> /srv/site/eink/
set -eu

WEB_HOST="${WEB_HOST:-deploy@<web-host>}"
KEY="${KEY:-$HOME/.ssh/web_host_deploy}"
SRC="${1:?usage: push.sh <local-folder> [subfolder]}"
DEST="${2:-}"

# -t keeps times (Caddy's ETag/Last-Modified), --chmod makes files world-readable for Caddy,
# --delay-updates makes the swap near atomic, no --delete unless you pass it on purpose.
exec rsync -rt --chmod=D755,F644 --delay-updates \
  -e "ssh -i $KEY -o BatchMode=yes -o ConnectTimeout=10" \
  "$SRC"/ "$WEB_HOST:${DEST:+$DEST/}"
