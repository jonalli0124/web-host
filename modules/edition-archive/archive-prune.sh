#!/bin/sh
# Hourly prune of the edition archive. Runs on the web host, as the user that owns /srv/site.
# Usage: archive-prune.sh <archive-folder>      (for example /srv/site/archive)
#
# The age of a picture comes from the date in its name (UTC), never from its mtime:
#   <id>.png         removed after 7 days when <id>-small.jpg is there as a file, after 30 days in any case
#   <id>-small.jpg   removed after 30 days
# Each delete is printed (the journal or cron mail keeps it). index.json is never read or written. A file whose
# name is not an edition name, and a symlink, stays.
set -eu
LC_ALL=C
export LC_ALL

DIR="${1:?usage: archive-prune.sh <archive-folder>}"
[ -d "$DIR" ] && [ ! -L "$DIR" ] || { printf 'archive-prune: not a folder: %s\n' "$DIR" >&2; exit 1; }
NOW="${NOW:-$(date -u +%s)}"
# A stamp has a fixed width, so as numbers without the dashes they compare as times.
stamp() { date -u -d "@$(($NOW - $1 * 86400))" +%Y%m%d%H%M; }
FULL_CUT=$(stamp 7)
SMALL_CUT=$(stamp 30)

# Print the YYYYMMDDHHMM of an edition id, or fail when the text is no edition id.
when() {
  case "$1" in
    [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]-[0-9][0-9][0-9][0-9]-am) ;;
    [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]-[0-9][0-9][0-9][0-9]-pm) ;;
    [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]-[0-9][0-9][0-9][0-9]-h[01][02468]) ;;
    [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]-[0-9][0-9][0-9][0-9]-h2[02]) ;;
    *) return 1 ;;
  esac
  printf '%s' "${1%-*}" | tr -d -
}

remove() {
  rm -f -- "$1"
  printf 'archive-prune: removed %s\n' "${1##*/}"
}

# Full pictures first, so that a late run still finds the small copy that allows the delete.
for file in "$DIR"/*.png; do
  [ -f "$file" ] && [ ! -L "$file" ] || continue
  name="${file##*/}"
  id="${name%.png}"
  at=$(when "$id") || continue
  small="$DIR/$id-small.jpg"
  if [ "$at" -lt "$SMALL_CUT" ]; then remove "$file"
  elif [ "$at" -lt "$FULL_CUT" ] && [ -f "$small" ] && [ ! -L "$small" ]; then remove "$file"
  fi
done
for file in "$DIR"/*-small.jpg; do
  [ -f "$file" ] && [ ! -L "$file" ] || continue
  name="${file##*/}"
  at=$(when "${name%-small.jpg}") || continue
  if [ "$at" -lt "$SMALL_CUT" ]; then remove "$file"; fi
done
