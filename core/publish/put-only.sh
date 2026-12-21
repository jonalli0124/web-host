#!/bin/sh
# Forced-command single-file publisher for web-host (rsync-free alternative to rrsync).
# Installed on the web host (e.g. /usr/local/bin/put-only.sh) and pinned in authorized_keys:
#   restrict,from="<publisher-ip>",command="/usr/local/bin/put-only.sh /srv/site /etc/web-host/put-<key>.names [max-bytes]" ssh-ed25519 ...
#
# Accepts `put <name>` or `put <name> <bytes>` in SSH_ORIGINAL_COMMAND, checks <name> against the
# host's names file, pins the target directory, streams stdin into a same-filesystem temp file up to
# the byte cap (verifying exact <bytes> when supplied), sets mode 0644, and atomically replaces the
# target. No delete verb, no folder creation, no symlink following.
#
# Names file: one exact relative path per line; blank lines and `#` lines are skipped. The line
# `@archive-edition` also admits archive/<id>.png and archive/<id>-small.jpg, where <id> is
# YYYY-MM-DD-HHMM-<slot> (UTC) and <slot> is am, pm or an even hour h00..h22. Those names are add-only:
# an existing name is never replaced, an identical retry exits 0, and different bytes are refused.
# An older copy of this script reads the line as a literal name that can never match (`@` is refused).
#
# Requires Linux with GNU coreutils or BusyBox `head -c`, `mv -T` and `ln -T`.
set -eu

# Keep character classes strictly ASCII and ${#NAME} in bytes regardless of caller locale.
LC_ALL=C
export LC_ALL

# Keep temp files unreadable to Caddy until size validation and chmod 0644 succeed.
umask 077

DEFAULT_MAX_BYTES=10485760
# 512 MiB (9 digits): keeps every valid value below 2^31 - 1 on 32-bit shells and BusyBox test.
HARD_MAX_BYTES=536870912
MAX_NAME_LEN=255

die() {
  printf 'put-only: %s\n' "$1" >&2
  exit 1
}

if [ "$#" -lt 2 ] || [ "$#" -gt 3 ]; then
  die "usage: put-only.sh <dest-dir> <names-file> [max-bytes]"
fi

DEST_DIR="$1"
NAMES_FILE="$2"
MAX_BYTES="${3:-$DEFAULT_MAX_BYTES}"

# Enforce 1-9 ASCII digits before numeric comparison so 32-bit `test` can never overflow or fail open.
case "$MAX_BYTES" in
  ''|0*|*[!0-9]*) die "refused: max-bytes must be a positive whole number" ;;
esac
[ "${#MAX_BYTES}" -le 9 ] || die "refused: max-bytes exceeds limit ($HARD_MAX_BYTES)"
[ "$MAX_BYTES" -ge 1 ] && [ "$MAX_BYTES" -le "$HARD_MAX_BYTES" ] || \
  die "refused: max-bytes exceeds limit ($HARD_MAX_BYTES)"

case "$DEST_DIR" in
  ''|/|-*) die "refused: invalid destination folder" ;;
esac
# Strip trailing slashes before -L so a symlink destination is detected, not followed.
while :; do
  case "$DEST_DIR" in
    */) DEST_DIR="${DEST_DIR%/}" ;;
    *) break ;;
  esac
done
[ -n "$DEST_DIR" ] || die "refused: invalid destination folder"
[ ! -L "$DEST_DIR" ] || die "refused: destination folder is a symlink"
[ -d "$DEST_DIR" ] || die "refused: destination folder does not exist"

# Require a readable regular file so a directory or FIFO cannot hang the policy read.
if [ ! -f "$NAMES_FILE" ] || [ ! -r "$NAMES_FILE" ]; then
  die "refused: names file unreadable"
fi

CMD="${SSH_ORIGINAL_COMMAND-}"
case "$CMD" in
  'put '*) REST="${CMD#put }" ;;
  *) die "refused: expected 'put <name> [bytes]'" ;;
esac

# Accept either `put <name>` or `put <name> <bytes>` (exact length rejects truncated transfers).
HAS_DECLARED=0
DECLARED_BYTES=""
case "$REST" in
  *' '*' '*) die "refused: unexpected extra arguments" ;;
  *' '*)
    NAME="${REST%% *}"
    DECLARED_BYTES="${REST#* }"
    HAS_DECLARED=1
    ;;
  *)
    NAME="$REST"
    ;;
esac

[ -n "$NAME" ] || die "refused: empty name"
[ "${#NAME}" -le "$MAX_NAME_LEN" ] || die "refused: name too long"

# Strict ASCII allowlist blocks spaces, extra args, newlines, control chars, globs, and shell punctuation.
# Keep aligned with client-side pre-check in core/publish/push.sh.
case "$NAME" in
  *[!A-Za-z0-9._/-]*) die "refused: invalid character in name" ;;
  /*|*/|*//*|-*|*/-*|.*|*/.*|*..*) die "refused: invalid path" ;;
esac

if [ "$HAS_DECLARED" -eq 1 ]; then
  case "$DECLARED_BYTES" in
    ''|0*|*[!0-9]*) die "refused: invalid byte count" ;;
  esac
  [ "${#DECLARED_BYTES}" -le 9 ] || die "refused: declared size exceeds max size ($MAX_BYTES bytes)"
  [ "$DECLARED_BYTES" -ge 1 ] && [ "$DECLARED_BYTES" -le "$MAX_BYTES" ] || \
    die "refused: declared size exceeds max size ($MAX_BYTES bytes)"
fi

# Return 0 only for archive/<id>.png or archive/<id>-small.jpg with a strictly valid <id>. The
# fixed shape is checked first, so the field splits below can only see digits and the slot.
is_archive_edition() {
  case "$1" in
    archive/*-small.jpg) id="${1#archive/}"; id="${id%-small.jpg}" ;;
    archive/*.png) id="${1#archive/}"; id="${id%.png}" ;;
    *) return 1 ;;
  esac
  case "$id" in
    [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]-[0-9][0-9][0-9][0-9]-am) ;;
    [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]-[0-9][0-9][0-9][0-9]-pm) ;;
    [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]-[0-9][0-9][0-9][0-9]-h0[02468]) ;;
    [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]-[0-9][0-9][0-9][0-9]-h1[02468]) ;;
    [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]-[0-9][0-9][0-9][0-9]-h2[02]) ;;
    *) return 1 ;;
  esac
  rest="${id#*-}"
  month="${rest%%-*}"
  rest="${rest#*-}"
  day="${rest%%-*}"
  rest="${rest#*-}"
  hhmm="${rest%%-*}"
  case "$month" in 0[1-9]|1[0-2]) ;; *) return 1 ;; esac
  case "$day" in 0[1-9]|[12][0-9]|3[01]) ;; *) return 1 ;; esac
  case "$hhmm" in [01][0-9][0-5][0-9]|2[0-3][0-5][0-9]) ;; *) return 1 ;; esac
  return 0
}

# Exact-name lines win and keep replace semantics; the directive only adds the add-only pattern.
matched=0
archive_on=0
while IFS= read -r line || [ -n "$line" ]; do
  case "$line" in
    ''|'#'*) continue ;;
  esac
  if [ "$line" = "$NAME" ]; then
    matched=1
    break
  fi
  if [ "$line" = "@archive-edition" ]; then
    archive_on=1
  fi
done < "$NAMES_FILE"
ADD_ONLY=0
if [ "$matched" -ne 1 ] && [ "$archive_on" -eq 1 ] && is_archive_edition "$NAME"; then
  matched=1
  ADD_ONLY=1
fi
[ "$matched" -eq 1 ] || die "refused: name not allowed"

# Pin DEST_DIR and walk each subfolder with `cd -P`, verifying `pwd -P` at every hop so a
# symlink swapped into any directory component cannot redirect writes outside DEST_DIR.
CDPATH= cd -P -- "$DEST_DIR"
EXPECTED_REAL=$(pwd -P)
REM="$NAME"
while :; do
  case "$REM" in
    */*)
      SEG="${REM%%/*}"
      REM="${REM#*/}"
      [ ! -L "./$SEG" ] || die "refused: destination path contains symlink"
      [ -d "./$SEG" ] || die "refused: destination folder does not exist"
      CDPATH= cd -P -- "./$SEG"
      EXPECTED_REAL="$EXPECTED_REAL/$SEG"
      CUR_REAL=$(pwd -P)
      [ "$CUR_REAL" = "$EXPECTED_REAL" ] || die "refused: destination path resolved through symlink"
      ;;
    *)
      BASE="$REM"
      break
      ;;
  esac
done

TARGET="./$BASE"
[ ! -L "$TARGET" ] || die "refused: target is a symlink"
[ ! -d "$TARGET" ] || die "refused: target is a directory"
if [ -e "$TARGET" ] && [ ! -f "$TARGET" ]; then
  die "refused: target is not a regular file"
fi

TMP=""
READER_PID=""
cleanup() {
  if [ -n "$READER_PID" ]; then
    kill -TERM "$READER_PID" 2>/dev/null || true
    wait "$READER_PID" 2>/dev/null || true
    READER_PID=""
  fi
  { exec 3>&-; } 2>/dev/null || true
  { exec 4<&-; } 2>/dev/null || true
  if [ -n "$TMP" ]; then
    rm -f -- "$TMP"
    TMP=""
  fi
}
on_signal() {
  cleanup
  exit 1
}
trap cleanup EXIT
trap on_signal HUP INT TERM PIPE

# Create the temp file atomically inside the pinned target directory using noclobber (O_CREAT|O_EXCL),
# holding fd 3 open so stdin writes directly to the newly created file without a second path lookup.
set -C
tries=0
while [ "$tries" -lt 8 ]; do
  rand=$(od -An -tx1 -N6 /dev/urandom | tr -d ' \t\r\n')
  [ -n "$rand" ] || die "failed: could not generate temp name"
  cand="./.put-only.$$.$rand"
  if { command exec 3>"$cand"; } 2>/dev/null; then
    TMP="$cand"
    break
  fi
  tries=$((tries + 1))
done
set +C
[ -n "$TMP" ] || die "failed: could not create temp file"

# Run the bounded reader as a child with preserved stdin (fd 4) so `wait` returns immediately on
# HUP/INT/TERM/PIPE, allowing on_signal to kill the reader and remove the temp file without stalling.
LIMIT=$((MAX_BYTES + 1))
exec 4<&0
head -c "$LIMIT" <&4 >&3 &
READER_PID="$!"
rc=0
wait "$READER_PID" || rc=$?
READER_PID=""
exec 3>&-
exec 4<&-
[ "$rc" -eq 0 ] || die "failed: input stream interrupted"

[ ! -L "$TMP" ] && [ -f "$TMP" ] || die "failed: temp file disappeared"

SIZE=$(wc -c < "$TMP" | tr -d ' \t\r\n')
case "$SIZE" in
  ''|*[!0-9]*) die "failed: could not measure input" ;;
esac
[ "${#SIZE}" -le 9 ] || die "refused: input exceeds max size ($MAX_BYTES bytes)"
[ "$SIZE" -gt 0 ] || die "refused: empty input"
[ "$SIZE" -le "$MAX_BYTES" ] || die "refused: input exceeds max size ($MAX_BYTES bytes)"
if [ "$HAS_DECLARED" -eq 1 ]; then
  [ "$SIZE" -eq "$DECLARED_BYTES" ] || \
    die "refused: received $SIZE bytes, expected $DECLARED_BYTES bytes"
fi

# Re-check target immediately before rename; -T refuses moving into a directory.
[ ! -L "$TARGET" ] || die "refused: target is a symlink"
[ ! -d "$TARGET" ] || die "refused: target is a directory"
if [ -e "$TARGET" ] && [ ! -f "$TARGET" ]; then
  die "refused: target is not a regular file"
fi

chmod 0644 -- "$TMP"

if [ "$ADD_ONLY" -eq 1 ]; then
  # link(2) never replaces an existing name, so a concurrent or earlier writer always wins; -T refuses
  # linking into a directory. The temp name is removed by cleanup, leaving only the target link.
  if ln -T -- "$TMP" "$TARGET" 2>/dev/null; then
    exit 0
  fi
  if [ -L "$TARGET" ] || [ ! -e "$TARGET" ]; then
    die "failed: could not link into place"
  fi
  [ -f "$TARGET" ] || die "refused: target is not a regular file"
  # A lost SSH reply makes the publisher retry; identical bytes mean the earlier write landed.
  if cmp -s -- "$TMP" "$TARGET"; then
    exit 0
  fi
  die "refused: $NAME already exists with different content"
fi

mv -f -T -- "$TMP" "$TARGET"
TMP=""
