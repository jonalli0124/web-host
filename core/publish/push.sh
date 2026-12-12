#!/bin/sh
# Push-in publisher. Runs on the trusted LAN box (a cron job or systemd timer), never on the web host.
# Supports two modes matching core/publish/authorized_keys.example:
#   rsync (default): copies a local folder into /srv/site over SSH (`rrsync /srv/site`).
#   put:             streams one local file to a listed remote name without rsync (`put-only.sh`).
#
# Usage:
#   push.sh <local-folder> [subfolder]
#     push.sh ~/site-build                        -> /srv/site/
#     push.sh ~/eink-out eink                     -> /srv/site/eink/
#   push.sh put <local-file> <remote-name>
#     push.sh put ~/eink-out/current.png eink/current.png
set -eu

WEB_HOST="${WEB_HOST:-deploy@<web-host>}"
KEY="${KEY:-$HOME/.ssh/web_host_deploy}"

# Preserve legacy 1- and 2-arg rsync calls when a local folder named `put` exists.
if [ "${1:-}" = "put" ] && { [ "$#" -ge 3 ] || [ ! -d "$1" ]; }; then
  if [ "$#" -ne 3 ]; then
    printf 'usage: push.sh put <local-file> <remote-name>\n' >&2
    exit 1
  fi
  LOCAL_FILE="$2"
  REMOTE_NAME="$3"
  if [ ! -f "$LOCAL_FILE" ] || [ ! -r "$LOCAL_FILE" ]; then
    printf 'push.sh: local file unreadable: %s\n' "$LOCAL_FILE" >&2
    exit 1
  fi
  # Keep name validation aligned with core/publish/put-only.sh (the host remains authoritative).
  LC_ALL=C
  export LC_ALL
  case "$REMOTE_NAME" in
    ''|*[!A-Za-z0-9._/-]*|/*|*/|*//*|-*|*/-*|.*|*/.*|*..*)
      printf 'push.sh: invalid remote name: %s\n' "$REMOTE_NAME" >&2
      exit 1
      ;;
  esac
  if [ "${#REMOTE_NAME}" -gt 255 ]; then
    printf 'push.sh: remote name too long: %s\n' "$REMOTE_NAME" >&2
    exit 1
  fi
  # Snapshot the file once so measurement and SSH transfer always read the exact same generation,
  # and send exact byte count so put-only.sh refuses truncated transfers if SSH drops mid-stream.
  umask 077
  STAGE=""
  cleanup_stage() {
    if [ -n "$STAGE" ]; then
      rm -f -- "$STAGE"
      STAGE=""
    fi
  }
  on_signal_stage() {
    cleanup_stage
    exit 1
  }
  trap cleanup_stage EXIT
  trap on_signal_stage HUP INT TERM PIPE
  STAGE=$(mktemp)
  cat < "$LOCAL_FILE" > "$STAGE"
  BYTES=$(wc -c < "$STAGE" | tr -d ' \t\r\n')
  case "$BYTES" in
    ''|0|0*|*[!0-9]*)
      printf 'push.sh: local file is empty or unreadable: %s\n' "$LOCAL_FILE" >&2
      exit 1
      ;;
  esac
  # -T avoids allocating a PTY so binary file bytes pass untouched over stdin.
  rc=0
  ssh -T -i "$KEY" -o BatchMode=yes -o ConnectTimeout=10 -- \
    "$WEB_HOST" "put $REMOTE_NAME $BYTES" < "$STAGE" || rc=$?
  exit "$rc"
fi

if [ "$#" -lt 1 ] || [ "$#" -gt 2 ]; then
  printf 'usage: push.sh <local-folder> [subfolder] | push.sh put <local-file> <remote-name>\n' >&2
  exit 1
fi

# Reject empty source string so `"$SRC"/` can never expand to `/`.
SRC="${1:?usage: push.sh <local-folder> [subfolder] | push.sh put <local-file> <remote-name>}"
DEST="${2:-}"

# -t keeps times (Caddy's ETag/Last-Modified), --chmod makes files world-readable for Caddy,
# --delay-updates makes the swap near atomic, no --delete unless you pass it on purpose.
exec rsync -rt --chmod=D755,F644 --delay-updates \
  -e "ssh -i $KEY -o BatchMode=yes -o ConnectTimeout=10" \
  "$SRC"/ "$WEB_HOST:${DEST:+$DEST/}"
