#!/bin/sh
# Hostile-input and happy-path test suite for core/publish/put-only.sh and core/publish/push.sh.
# Runs on Linux (GNU coreutils or BusyBox) with no SSH daemon or network access. Exits 0 if all cases pass.
set -eu

LC_ALL=C
export LC_ALL

SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
PUT_ONLY="$SCRIPT_DIR/put-only.sh"
PUSH_SH="$SCRIPT_DIR/push.sh"

TMP_ROOT=$(mktemp -d)
cleanup() {
  rm -rf -- "$TMP_ROOT"
}
trap cleanup EXIT

SITE="$TMP_ROOT/site"
OUTSIDE="$TMP_ROOT/outside"
NAMES="$TMP_ROOT/allowed.names"
mkdir -p -- "$SITE/eink" "$SITE/adir" "$OUTSIDE"

# Target outside the site tree to prove symlinks never leak writes outside /srv/site.
printf 'outside-original' > "$OUTSIDE/secret.txt"
ln -s -- "$OUTSIDE/secret.txt" "$SITE/sym.html"
ln -s -- "$OUTSIDE/does-not-exist.txt" "$SITE/dangling.html"
ln -s -- "$OUTSIDE" "$SITE/symdir"
ln -s -- "$SITE" "$TMP_ROOT/site-link"
mkfifo "$SITE/afifo"

# Deliberately include hostile entries in the names file too, to verify put-only.sh rejects them
# even if an operator accidentally lists an unsafe name.
cat > "$NAMES" <<'EOF'
# Allowed static assets for this key

index.html
eink/current.png
eink/index.json
sym.html
dangling.html
symdir/escape.html
adir
afifo
missing_sub/file.html
../escape.txt
-rf
eink/-rf
.htaccess
.put-only.123456
*
a b.html
EOF
# Append a CRLF-terminated entry to verify CRLF names lines fail closed.
printf 'crlf.html\r\n' >> "$NAMES"

PASS=0
FAIL=0

assert_no_stray_temps() {
  case_name="$1"
  strays=$(find "$SITE" "$OUTSIDE" -name '.put-only.*' 2>/dev/null || true)
  if [ -n "$strays" ]; then
    printf 'FAIL [%s]: stray temp files left behind: %s\n' "$case_name" "$strays" >&2
    FAIL=$((FAIL + 1))
    return 1
  fi
  return 0
}

expect_ok() {
  case_name="$1"
  cmd_val="$2"
  dest="$3"
  names_path="$4"
  cap="$5"
  in_file="$6"

  if [ -n "$cap" ]; then
    if SSH_ORIGINAL_COMMAND="$cmd_val" sh "$PUT_ONLY" "$dest" "$names_path" "$cap" < "$in_file" >/dev/null 2>&1; then
      if assert_no_stray_temps "$case_name"; then
        PASS=$((PASS + 1))
      fi
    else
      printf 'FAIL [%s]: expected exit 0, got non-zero\n' "$case_name" >&2
      FAIL=$((FAIL + 1))
    fi
  else
    if SSH_ORIGINAL_COMMAND="$cmd_val" sh "$PUT_ONLY" "$dest" "$names_path" < "$in_file" >/dev/null 2>&1; then
      if assert_no_stray_temps "$case_name"; then
        PASS=$((PASS + 1))
      fi
    else
      printf 'FAIL [%s]: expected exit 0, got non-zero\n' "$case_name" >&2
      FAIL=$((FAIL + 1))
    fi
  fi
}

expect_fail() {
  case_name="$1"
  cmd_val="$2"
  dest="$3"
  names_path="$4"
  cap="$5"
  in_file="$6"

  rc=0
  if [ -n "$cap" ]; then
    SSH_ORIGINAL_COMMAND="$cmd_val" sh "$PUT_ONLY" "$dest" "$names_path" "$cap" < "$in_file" >/dev/null 2>&1 || rc=$?
  else
    SSH_ORIGINAL_COMMAND="$cmd_val" sh "$PUT_ONLY" "$dest" "$names_path" < "$in_file" >/dev/null 2>&1 || rc=$?
  fi
  if [ "$rc" -ne 0 ]; then
    if assert_no_stray_temps "$case_name"; then
      PASS=$((PASS + 1))
    fi
  else
    printf 'FAIL [%s]: expected refusal (non-zero), got exit 0\n' "$case_name" >&2
    FAIL=$((FAIL + 1))
  fi
}

assert_file_mode_644() {
  case_name="$1"
  path="$2"
  mode=$(stat -c '%a' -- "$path" 2>/dev/null || echo missing)
  if [ "$mode" = "644" ]; then
    PASS=$((PASS + 1))
  else
    printf 'FAIL [%s]: expected mode 644, got %s\n' "$case_name" "$mode" >&2
    FAIL=$((FAIL + 1))
  fi
}

assert_file_eq() {
  case_name="$1"
  actual="$2"
  expected="$3"
  if cmp -s -- "$actual" "$expected"; then
    PASS=$((PASS + 1))
  else
    printf 'FAIL [%s]: file content mismatch for %s\n' "$case_name" "$actual" >&2
    FAIL=$((FAIL + 1))
  fi
}

# Fixture payloads
PAYLOAD_V1="$TMP_ROOT/v1.html"
PAYLOAD_V2="$TMP_ROOT/v2.html"
PAYLOAD_BIN="$TMP_ROOT/sample.bin"
PAYLOAD_EMPTY="$TMP_ROOT/empty.bin"
PAYLOAD_10="$TMP_ROOT/len10.bin"
PAYLOAD_16="$TMP_ROOT/exact16.bin"
PAYLOAD_17="$TMP_ROOT/over17.bin"
PAYLOAD_OVER_DEFAULT="$TMP_ROOT/over_default.bin"

printf '<h1>hello v1</h1>\n' > "$PAYLOAD_V1"
printf '<h1>hello v2</h1>\n' > "$PAYLOAD_V2"
printf '\211PNG\r\n\032\n\000\000\000\rIHDR\000\001' > "$PAYLOAD_BIN"
: > "$PAYLOAD_EMPTY"
printf '0123456789' > "$PAYLOAD_10"
printf '0123456789abcdef' > "$PAYLOAD_16"
printf '0123456789abcdefX' > "$PAYLOAD_17"
dd if=/dev/zero of="$PAYLOAD_OVER_DEFAULT" bs=1048576 count=11 2>/dev/null

# --- Happy paths ---
expect_ok "happy root file" "put index.html" "$SITE" "$NAMES" "" "$PAYLOAD_V1"
assert_file_eq "happy root content" "$SITE/index.html" "$PAYLOAD_V1"
assert_file_mode_644 "happy root mode" "$SITE/index.html"

expect_ok "happy atomic overwrite" "put index.html" "$SITE" "$NAMES" "" "$PAYLOAD_V2"
assert_file_eq "happy overwrite content" "$SITE/index.html" "$PAYLOAD_V2"
assert_file_mode_644 "happy overwrite mode" "$SITE/index.html"

expect_ok "happy subfolder binary with NULs" "put eink/current.png" "$SITE" "$NAMES" "" "$PAYLOAD_BIN"
assert_file_eq "happy subfolder binary content" "$SITE/eink/current.png" "$PAYLOAD_BIN"
assert_file_mode_644 "happy subfolder binary mode" "$SITE/eink/current.png"

expect_ok "happy exact custom cap (16 bytes)" "put eink/index.json" "$SITE" "$NAMES" "16" "$PAYLOAD_16"
assert_file_eq "happy exact custom cap content" "$SITE/eink/index.json" "$PAYLOAD_16"

expect_ok "happy declared byte count exact match" "put eink/index.json 16" "$SITE" "$NAMES" "16" "$PAYLOAD_16"
assert_file_eq "happy declared byte count content" "$SITE/eink/index.json" "$PAYLOAD_16"

# --- Hostile SSH_ORIGINAL_COMMAND inputs ---
rc=0
env -u SSH_ORIGINAL_COMMAND sh "$PUT_ONLY" "$SITE" "$NAMES" < "$PAYLOAD_V1" >/dev/null 2>&1 || rc=$?
if [ "$rc" -ne 0 ] && assert_no_stray_temps "unset SSH_ORIGINAL_COMMAND"; then
  PASS=$((PASS + 1))
else
  printf 'FAIL [unset SSH_ORIGINAL_COMMAND]: expected refusal\n' >&2
  FAIL=$((FAIL + 1))
fi

expect_fail "empty command" "" "$SITE" "$NAMES" "" "$PAYLOAD_V1"
expect_fail "leading space command" " put index.html" "$SITE" "$NAMES" "" "$PAYLOAD_V1"
expect_fail "bare put" "put" "$SITE" "$NAMES" "" "$PAYLOAD_V1"
expect_fail "put with trailing space only" "put " "$SITE" "$NAMES" "" "$PAYLOAD_V1"
expect_fail "non-put verb rm" "rm index.html" "$SITE" "$NAMES" "" "$PAYLOAD_V1"
expect_fail "non-put verb delete" "delete index.html" "$SITE" "$NAMES" "" "$PAYLOAD_V1"
expect_fail "uppercase verb PUT" "PUT index.html" "$SITE" "$NAMES" "" "$PAYLOAD_V1"
expect_fail "extra non-numeric argument" "put index.html extra" "$SITE" "$NAMES" "" "$PAYLOAD_V1"
expect_fail "third argument after bytes" "put index.html 16 extra" "$SITE" "$NAMES" "" "$PAYLOAD_16"
expect_fail "double space before name" "put  index.html" "$SITE" "$NAMES" "" "$PAYLOAD_V1"
expect_fail "trailing space after name" "put index.html " "$SITE" "$NAMES" "" "$PAYLOAD_V1"
expect_fail "space inside listed name" "put a b.html" "$SITE" "$NAMES" "" "$PAYLOAD_V1"

expect_fail "dot-dot escape listed" "put ../escape.txt" "$SITE" "$NAMES" "" "$PAYLOAD_V1"
expect_fail "dot-dot inside subfolder" "put eink/../index.html" "$SITE" "$NAMES" "" "$PAYLOAD_V1"
expect_fail "bare dot-dot" "put .." "$SITE" "$NAMES" "" "$PAYLOAD_V1"
expect_fail "double dot in name" "put a..b" "$SITE" "$NAMES" "" "$PAYLOAD_V1"
expect_fail "leading slash" "put /index.html" "$SITE" "$NAMES" "" "$PAYLOAD_V1"
expect_fail "absolute /etc/passwd" "put /etc/passwd" "$SITE" "$NAMES" "" "$PAYLOAD_V1"
expect_fail "trailing slash" "put eink/" "$SITE" "$NAMES" "" "$PAYLOAD_V1"
expect_fail "double slash" "put eink//current.png" "$SITE" "$NAMES" "" "$PAYLOAD_V1"

expect_fail "leading dash root (listed)" "put -rf" "$SITE" "$NAMES" "" "$PAYLOAD_V1"
expect_fail "leading dash subfolder (listed)" "put eink/-rf" "$SITE" "$NAMES" "" "$PAYLOAD_V1"
expect_fail "dotfile .htaccess (listed)" "put .htaccess" "$SITE" "$NAMES" "" "$PAYLOAD_V1"
expect_fail "temp file collision (listed)" "put .put-only.123456" "$SITE" "$NAMES" "" "$PAYLOAD_V1"
expect_fail "current dir dot" "put ." "$SITE" "$NAMES" "" "$PAYLOAD_V1"
expect_fail "dot slash prefix" "put ./index.html" "$SITE" "$NAMES" "" "$PAYLOAD_V1"

# Control characters and newlines (suffix x stripped so command substitution keeps trailing \n)
CMD_TRAIL_NL=$(printf 'put index.html\nx')
CMD_TRAIL_NL="${CMD_TRAIL_NL%x}"
CMD_BYTES_NL=$(printf 'put index.html 16\nx')
CMD_BYTES_NL="${CMD_BYTES_NL%x}"
CMD_MID_NL=$(printf 'put index.html\nrm -rf /')
CMD_CR=$(printf 'put index.html\rx')
CMD_CR="${CMD_CR%x}"
CMD_TAB=$(printf 'put index.html\textra')

expect_fail "trailing newline" "$CMD_TRAIL_NL" "$SITE" "$NAMES" "" "$PAYLOAD_V1"
expect_fail "trailing newline after bytes" "$CMD_BYTES_NL" "$SITE" "$NAMES" "" "$PAYLOAD_16"
expect_fail "embedded newline" "$CMD_MID_NL" "$SITE" "$NAMES" "" "$PAYLOAD_V1"
expect_fail "carriage return" "$CMD_CR" "$SITE" "$NAMES" "" "$PAYLOAD_V1"
expect_fail "tab character" "$CMD_TAB" "$SITE" "$NAMES" "" "$PAYLOAD_V1"

expect_fail "glob star (listed)" "put *" "$SITE" "$NAMES" "" "$PAYLOAD_V1"
expect_fail "glob pattern star" "put index.*" "$SITE" "$NAMES" "" "$PAYLOAD_V1"
expect_fail "glob pattern qmark" "put index.htm?" "$SITE" "$NAMES" "" "$PAYLOAD_V1"
expect_fail "glob brackets" "put [i]ndex.html" "$SITE" "$NAMES" "" "$PAYLOAD_V1"
expect_fail "backslash" 'put eink\current.png' "$SITE" "$NAMES" "" "$PAYLOAD_V1"
expect_fail "shell semicolon" "put index.html;id" "$SITE" "$NAMES" "" "$PAYLOAD_V1"
expect_fail "comment line as name" "put # Allowed static assets for this key" "$SITE" "$NAMES" "" "$PAYLOAD_V1"
expect_fail "CRLF line in names file fails closed" "put crlf.html" "$SITE" "$NAMES" "" "$PAYLOAD_V1"

# Build a 260-byte name dynamically without embedding a long literal line.
LONG_NAME="zzzzzzzzzz"
LONG_NAME="${LONG_NAME}${LONG_NAME}${LONG_NAME}${LONG_NAME}${LONG_NAME}"
LONG_NAME="${LONG_NAME}${LONG_NAME}${LONG_NAME}${LONG_NAME}${LONG_NAME}zzzzz.html"
expect_fail "very long name (>255)" "put $LONG_NAME" "$SITE" "$NAMES" "" "$PAYLOAD_V1"
expect_fail "unlisted name" "put not-allowed.html" "$SITE" "$NAMES" "" "$PAYLOAD_V1"

# --- Stdin edge cases, declared byte length & size caps ---
expect_fail "empty stdin (0 bytes)" "put index.html" "$SITE" "$NAMES" "" "$PAYLOAD_EMPTY"
assert_file_eq "empty stdin preserved existing file" "$SITE/index.html" "$PAYLOAD_V2"

expect_fail "truncated transfer (received 10, declared 16)" "put eink/index.json 16" "$SITE" "$NAMES" "" "$PAYLOAD_10"
assert_file_eq "truncated transfer preserved existing file" "$SITE/eink/index.json" "$PAYLOAD_16"

# Verify refusal messages after temp-file creation still reach stderr (not silenced by exec 3>).
TRUNC_ERR=$(SSH_ORIGINAL_COMMAND="put eink/index.json 16" sh "$PUT_ONLY" "$SITE" "$NAMES" < "$PAYLOAD_10" 2>&1 >/dev/null || true)
case "$TRUNC_ERR" in
  *'received 10 bytes, expected 16 bytes'*) PASS=$((PASS + 1)) ;;
  *)
    printf 'FAIL [truncated transfer stderr message]: got %s\n' "$TRUNC_ERR" >&2
    FAIL=$((FAIL + 1))
    ;;
esac

expect_fail "extra bytes vs declared (received 16, declared 10)" "put eink/index.json 10" "$SITE" "$NAMES" "" "$PAYLOAD_16"
assert_file_eq "extra bytes vs declared preserved existing file" "$SITE/eink/index.json" "$PAYLOAD_16"

expect_fail "declared bytes zero" "put eink/index.json 0" "$SITE" "$NAMES" "" "$PAYLOAD_16"
expect_fail "declared bytes leading zero" "put eink/index.json 016" "$SITE" "$NAMES" "" "$PAYLOAD_16"
expect_fail "declared bytes negative" "put eink/index.json -16" "$SITE" "$NAMES" "" "$PAYLOAD_16"
expect_fail "declared bytes exceeds custom cap" "put eink/index.json 32" "$SITE" "$NAMES" "16" "$PAYLOAD_16"
expect_fail "declared bytes 32-bit overflow (3000000000)" "put eink/index.json 3000000000" "$SITE" "$NAMES" "" "$PAYLOAD_16"

expect_fail "exceeds custom cap (17 > 16)" "put eink/index.json" "$SITE" "$NAMES" "16" "$PAYLOAD_17"
assert_file_eq "oversized preserved existing file" "$SITE/eink/index.json" "$PAYLOAD_16"

expect_fail "exceeds default 10 MiB cap" "put index.html" "$SITE" "$NAMES" "" "$PAYLOAD_OVER_DEFAULT"
assert_file_eq "default cap failure preserved existing file" "$SITE/index.html" "$PAYLOAD_V2"

# --- Signal cleanup while reader is stalled on open stdin ---
test_signal_cleanup() {
  sig="$1"
  case_name="signal $sig cleans up stalled upload"
  STALL_FIFO="$TMP_ROOT/stall-$sig.fifo"
  mkfifo "$STALL_FIFO"
  # Hold the write end open in a background subshell so head blocks reading stdin.
  (sleep 10 > "$STALL_FIFO") &
  WRITER_PID=$!
  SSH_ORIGINAL_COMMAND="put index.html" sh "$PUT_ONLY" "$SITE" "$NAMES" < "$STALL_FIFO" >/dev/null 2>&1 &
  PUT_PID=$!

  # Wait briefly for put-only.sh to create its temp file and enter wait on head.
  found=""
  tries=0
  while [ "$tries" -lt 40 ]; do
    found=$(find "$SITE" -maxdepth 1 -name '.put-only.*' 2>/dev/null || true)
    [ -n "$found" ] && break
    sleep 0.05
    tries=$((tries + 1))
  done

  kill "-$sig" "$PUT_PID" 2>/dev/null || true
  rc=0
  wait "$PUT_PID" || rc=$?
  # Confirm put-only.sh exited promptly while the 10s FIFO writer was still alive holding stdin open.
  writer_still_alive=0
  if kill -0 "$WRITER_PID" 2>/dev/null; then
    writer_still_alive=1
  fi
  kill -TERM "$WRITER_PID" 2>/dev/null || true
  wait "$WRITER_PID" 2>/dev/null || true
  rm -f -- "$STALL_FIFO"

  if [ -n "$found" ] && [ "$rc" -ne 0 ] && [ "$writer_still_alive" -eq 1 ] && assert_no_stray_temps "$case_name"; then
    PASS=$((PASS + 1))
  else
    printf 'FAIL [%s]: temp_seen=%s rc=%s prompt_exit=%s\n' \
      "$case_name" "$( [ -n "$found" ] && echo yes || echo no )" "$rc" "$writer_still_alive" >&2
    FAIL=$((FAIL + 1))
  fi
}

test_signal_cleanup TERM
test_signal_cleanup HUP
assert_file_eq "signal cleanup preserved existing file" "$SITE/index.html" "$PAYLOAD_V2"

# --- Host filesystem hostile conditions ---
expect_fail "target is live symlink" "put sym.html" "$SITE" "$NAMES" "" "$PAYLOAD_V1"
printf 'outside-original' > "$TMP_ROOT/expected-outside"
assert_file_eq "live symlink target untouched" "$OUTSIDE/secret.txt" "$TMP_ROOT/expected-outside"

expect_fail "target is dangling symlink" "put dangling.html" "$SITE" "$NAMES" "" "$PAYLOAD_V1"
if [ ! -e "$OUTSIDE/does-not-exist.txt" ]; then
  PASS=$((PASS + 1))
else
  printf 'FAIL [dangling symlink]: created file outside site\n' >&2
  FAIL=$((FAIL + 1))
fi

expect_fail "parent folder is symlink" "put symdir/escape.html" "$SITE" "$NAMES" "" "$PAYLOAD_V1"
if [ ! -e "$OUTSIDE/escape.html" ]; then
  PASS=$((PASS + 1))
else
  printf 'FAIL [symlink parent]: wrote file through symlink dir\n' >&2
  FAIL=$((FAIL + 1))
fi

expect_fail "destination root is symlink" "put index.html" "$TMP_ROOT/site-link" "$NAMES" "" "$PAYLOAD_V1"
expect_fail "destination root is symlink with trailing slash" "put index.html" "$TMP_ROOT/site-link/" "$NAMES" "" "$PAYLOAD_V1"

expect_fail "target is existing directory" "put adir" "$SITE" "$NAMES" "" "$PAYLOAD_V1"
if [ -z "$(ls -A -- "$SITE/adir")" ]; then
  PASS=$((PASS + 1))
else
  printf 'FAIL [target is dir]: wrote inside directory\n' >&2
  FAIL=$((FAIL + 1))
fi

expect_fail "target is FIFO (non-regular file)" "put afifo" "$SITE" "$NAMES" "" "$PAYLOAD_V1"
if [ -p "$SITE/afifo" ]; then
  PASS=$((PASS + 1))
else
  printf 'FAIL [target is FIFO]: FIFO was replaced or removed\n' >&2
  FAIL=$((FAIL + 1))
fi

expect_fail "missing destination root" "put index.html" "$TMP_ROOT/no-such-dir" "$NAMES" "" "$PAYLOAD_V1"
expect_fail "missing destination subfolder" "put missing_sub/file.html" "$SITE" "$NAMES" "" "$PAYLOAD_V1"
if [ ! -e "$SITE/missing_sub" ]; then
  PASS=$((PASS + 1))
else
  printf 'FAIL [missing subfolder]: unexpectedly created subfolder\n' >&2
  FAIL=$((FAIL + 1))
fi

# --- Host config & argument validation ---
expect_fail "missing names file" "put index.html" "$SITE" "$TMP_ROOT/no-such.names" "" "$PAYLOAD_V1"
expect_fail "directory as names file" "put index.html" "$SITE" "$SITE" "" "$PAYLOAD_V1"
expect_fail "max-bytes zero" "put index.html" "$SITE" "$NAMES" "0" "$PAYLOAD_V1"
expect_fail "max-bytes leading zero" "put index.html" "$SITE" "$NAMES" "016" "$PAYLOAD_V1"
expect_fail "max-bytes negative" "put index.html" "$SITE" "$NAMES" "-5" "$PAYLOAD_V1"
expect_fail "max-bytes non-numeric" "put index.html" "$SITE" "$NAMES" "10m" "$PAYLOAD_V1"
expect_fail "max-bytes above 512 MiB hard limit" "put index.html" "$SITE" "$NAMES" "536870913" "$PAYLOAD_V1"
expect_fail "max-bytes 10-digit 32-bit overflow (2147483648)" "put index.html" "$SITE" "$NAMES" "2147483648" "$PAYLOAD_V1"
expect_fail "max-bytes 10-digit 32-bit overflow (3000000000)" "put index.html" "$SITE" "$NAMES" "3000000000" "$PAYLOAD_V1"
expect_fail "max-bytes 10-digit 32-bit overflow (9999999999)" "put index.html" "$SITE" "$NAMES" "9999999999" "$PAYLOAD_V1"

rc=0
SSH_ORIGINAL_COMMAND="put index.html" sh "$PUT_ONLY" "$SITE" "$NAMES" "1024" "extra" < "$PAYLOAD_V1" >/dev/null 2>&1 || rc=$?
if [ "$rc" -ne 0 ]; then
  PASS=$((PASS + 1))
else
  printf 'FAIL [extra 4th arg]: expected refusal\n' >&2
  FAIL=$((FAIL + 1))
fi

# --- @archive-edition add-only pattern ---
# The directive enables one fixed pattern under archive/; names it admits are written add-only, while
# exact-name lines (archive/index.json) keep the temp-then-rename replace.
mkdir -p -- "$SITE/archive"
NAMES_ARCH="$TMP_ROOT/archive.names"
NAMES_NOARCH="$TMP_ROOT/archive-off.names"
NAMES_ARCH_SPACED="$TMP_ROOT/archive-spaced.names"
cat > "$NAMES_ARCH" <<'EOF'
# Edition archive key
@archive-edition
archive/index.json
EOF
cat > "$NAMES_NOARCH" <<'EOF'
archive/index.json
EOF
# A directive with stray whitespace must not enable the pattern (lines are compared exactly).
printf ' @archive-edition\n@archive-edition \n' > "$NAMES_ARCH_SPACED"

AID="2026-12-21-0930-am"
expect_ok "archive new png accepted" "put archive/$AID.png" "$SITE" "$NAMES_ARCH" "" "$PAYLOAD_BIN"
assert_file_eq "archive new png content" "$SITE/archive/$AID.png" "$PAYLOAD_BIN"
assert_file_mode_644 "archive new png mode" "$SITE/archive/$AID.png"

expect_ok "archive new small jpg accepted" "put archive/$AID-small.jpg" "$SITE" "$NAMES_ARCH" "" "$PAYLOAD_V1"
assert_file_eq "archive new small jpg content" "$SITE/archive/$AID-small.jpg" "$PAYLOAD_V1"
assert_file_mode_644 "archive new small jpg mode" "$SITE/archive/$AID-small.jpg"

BIN_BYTES=$(wc -c < "$PAYLOAD_BIN" | tr -d ' \t\r\n')
expect_ok "archive pm slot with declared bytes" "put archive/2026-01-31-2359-pm.png $BIN_BYTES" "$SITE" "$NAMES_ARCH" "" "$PAYLOAD_BIN"
expect_ok "archive even-hour slot h00" "put archive/2026-02-01-0000-h00.png" "$SITE" "$NAMES_ARCH" "" "$PAYLOAD_BIN"
expect_ok "archive even-hour slot h22" "put archive/2026-12-31-2200-h22-small.jpg" "$SITE" "$NAMES_ARCH" "" "$PAYLOAD_BIN"

# A lost SSH reply makes the publisher retry: identical bytes must succeed without a rewrite.
expect_ok "archive identical retry exits 0" "put archive/$AID.png" "$SITE" "$NAMES_ARCH" "" "$PAYLOAD_BIN"
assert_file_eq "archive identical retry content" "$SITE/archive/$AID.png" "$PAYLOAD_BIN"
expect_ok "archive identical retry small jpg" "put archive/$AID-small.jpg" "$SITE" "$NAMES_ARCH" "" "$PAYLOAD_V1"

expect_fail "archive different-bytes retry refused" "put archive/$AID.png" "$SITE" "$NAMES_ARCH" "" "$PAYLOAD_V2"
assert_file_eq "archive different-bytes retry left original" "$SITE/archive/$AID.png" "$PAYLOAD_BIN"
assert_file_mode_644 "archive different-bytes retry kept mode" "$SITE/archive/$AID.png"
ARCH_ERR=$(SSH_ORIGINAL_COMMAND="put archive/$AID.png" sh "$PUT_ONLY" "$SITE" "$NAMES_ARCH" < "$PAYLOAD_V2" 2>&1 >/dev/null || true)
case "$ARCH_ERR" in
  *'already exists'*) PASS=$((PASS + 1)) ;;
  *)
    printf 'FAIL [archive different-bytes stderr message]: got %s\n' "$ARCH_ERR" >&2
    FAIL=$((FAIL + 1))
    ;;
esac

# Exact-name lines keep replace semantics even when the directive is on.
expect_ok "archive index.json first write" "put archive/index.json" "$SITE" "$NAMES_ARCH" "" "$PAYLOAD_V1"
expect_ok "archive index.json replaces" "put archive/index.json" "$SITE" "$NAMES_ARCH" "" "$PAYLOAD_V2"
assert_file_eq "archive index.json replaced content" "$SITE/archive/index.json" "$PAYLOAD_V2"
expect_ok "archive index.json replaces without directive" "put archive/index.json" "$SITE" "$NAMES_NOARCH" "" "$PAYLOAD_V1"
assert_file_eq "archive index.json replaced content without directive" "$SITE/archive/index.json" "$PAYLOAD_V1"

# Without the directive, pattern names are refused exactly as any unlisted name.
expect_fail "archive name refused without directive" "put archive/2026-03-01-1200-pm.png" "$SITE" "$NAMES_NOARCH" "" "$PAYLOAD_BIN"
expect_fail "archive name refused by default names file" "put archive/2026-03-01-1200-pm.png" "$SITE" "$NAMES" "" "$PAYLOAD_BIN"
expect_fail "archive name refused with spaced directive" "put archive/2026-03-01-1200-pm.png" "$SITE" "$NAMES_ARCH_SPACED" "" "$PAYLOAD_BIN"
if [ ! -e "$SITE/archive/2026-03-01-1200-pm.png" ]; then
  PASS=$((PASS + 1))
else
  printf 'FAIL [archive refused without directive]: file was created\n' >&2
  FAIL=$((FAIL + 1))
fi

# An older script compares `@archive-edition` as a literal name; it can never be a path, so it fails closed.
expect_fail "directive line is not a usable name" "put @archive-edition" "$SITE" "$NAMES_ARCH" "" "$PAYLOAD_V1"
expect_fail "directive line under archive is not a usable name" "put archive/@archive-edition" "$SITE" "$NAMES_ARCH" "" "$PAYLOAD_V1"
if [ ! -e "$SITE/@archive-edition" ] && [ ! -e "$SITE/archive/@archive-edition" ]; then
  PASS=$((PASS + 1))
else
  printf 'FAIL [directive as name]: created a file named after the directive\n' >&2
  FAIL=$((FAIL + 1))
fi

for bad in \
  "archive/2026-12-21-0930-h01.png" \
  "archive/2026-12-21-0930-h24.png" \
  "archive/2026-12-21-0930-h2.png" \
  "archive/2026-12-21-0930-h000.png" \
  "archive/2026-12-21-0930-AM.png" \
  "archive/2026-12-21-0930-amx.png" \
  "archive/2026-12-21-0930-.png" \
  "archive/2026-13-21-0930-am.png" \
  "archive/2026-00-21-0930-am.png" \
  "archive/2026-12-00-0930-am.png" \
  "archive/2026-12-32-0930-am.png" \
  "archive/2026-12-21-2430-am.png" \
  "archive/2026-12-21-0960-am.png" \
  "archive/226-12-21-0930-am.png" \
  "archive/20261-12-21-0930-am.png" \
  "archive/2026-1-21-0930-am.png" \
  "archive/2026-12-21-930-am.png" \
  "archive/2026-12-21-0930.png" \
  "archive/2026-12-21-0930-am.jpg" \
  "archive/2026-12-21-0930-am-small.png" \
  "archive/2026-12-21-0930-am.jpeg" \
  "archive/2026-12-21-0930-am.PNG" \
  "archive/2026-12-21-0930-am.png.png" \
  "archive/2026-12-21-0930-am-small-small.jpg" \
  "archive/2026-12-21-0930-am-big.jpg" \
  "archive/x/2026-12-21-0930-am.png" \
  "archive/2026-12-21-0930-am/x.png" \
  "archive/../2026-12-21-0930-am.png" \
  "archive/..2026-12-21-0930-am.png" \
  "archive//2026-12-21-0930-am.png" \
  "archive/.2026-12-21-0930-am.png" \
  "Archive/2026-12-21-0930-am.png" \
  "archives/2026-12-21-0930-am.png" \
  "2026-12-21-0930-am.png" \
  "eink/2026-12-21-0930-am.png" \
  "archive/index2.json"
do
  expect_fail "archive malformed $bad" "put $bad" "$SITE" "$NAMES_ARCH" "" "$PAYLOAD_BIN"
done
CMD_ARCH_NL=$(printf 'put archive/2026-12-21-0930-pm.png\nx')
CMD_ARCH_NL="${CMD_ARCH_NL%x}"
expect_fail "archive name with trailing newline" "$CMD_ARCH_NL" "$SITE" "$NAMES_ARCH" "" "$PAYLOAD_BIN"
if [ ! -e "$SITE/archive/2026-12-21-0930-pm.png" ] && [ ! -e "$SITE/archive/x" ]; then
  PASS=$((PASS + 1))
else
  printf 'FAIL [archive malformed]: a refused name was created\n' >&2
  FAIL=$((FAIL + 1))
fi

# Hostile targets on pattern names: never follow a symlink, never link into a directory.
ln -s -- "$OUTSIDE/secret.txt" "$SITE/archive/2026-04-01-0800-h08.png"
expect_fail "archive target is symlink" "put archive/2026-04-01-0800-h08.png" "$SITE" "$NAMES_ARCH" "" "$PAYLOAD_BIN"
assert_file_eq "archive symlink target untouched" "$OUTSIDE/secret.txt" "$TMP_ROOT/expected-outside"
ln -s -- "$OUTSIDE/archive-dangling.png" "$SITE/archive/2026-04-01-0800-h10.png"
expect_fail "archive target is dangling symlink" "put archive/2026-04-01-0800-h10.png" "$SITE" "$NAMES_ARCH" "" "$PAYLOAD_BIN"
mkdir -p -- "$SITE/archive/2026-04-01-0800-h12.png"
expect_fail "archive target is directory" "put archive/2026-04-01-0800-h12.png" "$SITE" "$NAMES_ARCH" "" "$PAYLOAD_BIN"
if [ ! -e "$OUTSIDE/archive-dangling.png" ] && [ -z "$(ls -A -- "$SITE/archive/2026-04-01-0800-h12.png")" ]; then
  PASS=$((PASS + 1))
else
  printf 'FAIL [archive hostile targets]: wrote through symlink or into directory\n' >&2
  FAIL=$((FAIL + 1))
fi
expect_fail "archive empty input" "put archive/2026-04-01-0800-h14.png" "$SITE" "$NAMES_ARCH" "" "$PAYLOAD_EMPTY"
expect_fail "archive truncated transfer" "put archive/2026-04-01-0800-h14.png 16" "$SITE" "$NAMES_ARCH" "" "$PAYLOAD_10"
if [ ! -e "$SITE/archive/2026-04-01-0800-h14.png" ]; then
  PASS=$((PASS + 1))
else
  printf 'FAIL [archive failed upload]: partial file was linked into place\n' >&2
  FAIL=$((FAIL + 1))
fi

# --- push.sh put mode & legacy rsync compatibility ---
STUB_BIN="$TMP_ROOT/bin"
SSH_LOG="$TMP_ROOT/ssh.log"
RSYNC_LOG="$TMP_ROOT/rsync.log"
mkdir -p -- "$STUB_BIN"

# Stub ssh logs exact ordered argv and forwards the remote command + stdin to put-only.sh.
cat > "$STUB_BIN/ssh" <<EOF
#!/bin/sh
set -eu
printf '%s\n' "\$@" > "$SSH_LOG"
while [ "\$#" -gt 0 ]; do
  case "\$1" in
    -T) shift ;;
    -i|-o) shift 2 ;;
    --) shift; break ;;
    *) break ;;
  esac
done
SSH_ORIGINAL_COMMAND="\$2" exec sh "$PUT_ONLY" "$SITE" "$NAMES"
EOF
chmod 0755 "$STUB_BIN/ssh"

# Stub rsync records exact ordered argv to verify backwards compatibility.
cat > "$STUB_BIN/rsync" <<EOF
#!/bin/sh
printf '%s\n' "\$@" > "$RSYNC_LOG"
EOF
chmod 0755 "$STUB_BIN/rsync"

rm -f -- "$SSH_LOG"
rc=0
PATH="$STUB_BIN:$PATH" WEB_HOST="deploy@test-host" KEY="/tmp/test-key" \
  sh "$PUSH_SH" put "$PAYLOAD_V1" "index.html" >/dev/null 2>&1 || rc=$?
if [ "$rc" -eq 0 ]; then
  PASS=$((PASS + 1))
else
  printf 'FAIL [push.sh put happy path]: non-zero exit (%s)\n' "$rc" >&2
  FAIL=$((FAIL + 1))
fi
assert_file_eq "push.sh put wrote payload" "$SITE/index.html" "$PAYLOAD_V1"
assert_no_stray_temps "push.sh put no strays"

# Verify exact ordered ssh argv including -T, BatchMode, ConnectTimeout, --, host, and exact byte count.
V1_BYTES=$(wc -c < "$PAYLOAD_V1" | tr -d ' \t\r\n')
cat > "$TMP_ROOT/expected-ssh.log" <<EOF
-T
-i
/tmp/test-key
-o
BatchMode=yes
-o
ConnectTimeout=10
--
deploy@test-host
put index.html $V1_BYTES
EOF
assert_file_eq "push.sh put exact ssh argv" "$SSH_LOG" "$TMP_ROOT/expected-ssh.log"

# Client-side validation must refuse invalid inputs BEFORE invoking ssh or rsync.
CLEAN_CWD="$TMP_ROOT/clean-cwd"
mkdir -p -- "$CLEAN_CWD"

expect_push_refused_without_transport() {
  case_name="$1"
  shift
  rm -f -- "$SSH_LOG" "$RSYNC_LOG"
  rc=0
  (
    cd "$CLEAN_CWD"
    PATH="$STUB_BIN:$PATH" WEB_HOST="deploy@test-host" KEY="/tmp/test-key" \
      sh "$PUSH_SH" "$@"
  ) >/dev/null 2>&1 || rc=$?
  if [ "$rc" -ne 0 ] && [ ! -e "$SSH_LOG" ] && [ ! -e "$RSYNC_LOG" ]; then
    PASS=$((PASS + 1))
  else
    printf 'FAIL [%s]: expected client refusal without invoking ssh/rsync (rc=%s, ssh=%s, rsync=%s)\n' \
      "$case_name" "$rc" "$( [ -e "$SSH_LOG" ] && echo yes || echo no )" \
      "$( [ -e "$RSYNC_LOG" ] && echo yes || echo no )" >&2
    FAIL=$((FAIL + 1))
  fi
}

expect_push_refused_without_transport "push.sh empty source rejected" ""
expect_push_refused_without_transport "push.sh empty source with subfolder rejected" "" "eink"
expect_push_refused_without_transport "push.sh put bad remote name" put "$PAYLOAD_V1" "../escape.txt"
expect_push_refused_without_transport "push.sh put missing local file" put "$TMP_ROOT/missing.file" "index.html"
expect_push_refused_without_transport "push.sh put empty local file" put "$PAYLOAD_EMPTY" "index.html"
expect_push_refused_without_transport "push.sh put too few args" put "$PAYLOAD_V1"
expect_push_refused_without_transport "push.sh put too many args" put "$PAYLOAD_V1" "index.html" "extra"

# Verify legacy rsync invocation passes the exact complete ordered argument list.
SRC_DIR="$TMP_ROOT/build"
mkdir -p -- "$SRC_DIR"
rm -f -- "$RSYNC_LOG"
rc=0
PATH="$STUB_BIN:$PATH" WEB_HOST="deploy@test-host" KEY="/tmp/test-key" \
  sh "$PUSH_SH" "$SRC_DIR" "eink" >/dev/null 2>&1 || rc=$?
cat > "$TMP_ROOT/expected-rsync.log" <<EOF
-rt
--chmod=D755,F644
--delay-updates
-e
ssh -i /tmp/test-key -o BatchMode=yes -o ConnectTimeout=10
$SRC_DIR/
deploy@test-host:eink/
EOF
if [ "$rc" -eq 0 ] && cmp -s -- "$RSYNC_LOG" "$TMP_ROOT/expected-rsync.log"; then
  PASS=$((PASS + 1))
else
  printf 'FAIL [push.sh legacy rsync exact argv]: rc=%s\n' "$rc" >&2
  FAIL=$((FAIL + 1))
fi

# Verify legacy 1- and 2-arg rsync callers with a local folder literally named `put` still work.
PUT_DIR_CWD="$TMP_ROOT/cwd-with-put"
mkdir -p -- "$PUT_DIR_CWD/put"

rm -f -- "$RSYNC_LOG"
rc=0
(
  cd "$PUT_DIR_CWD"
  PATH="$STUB_BIN:$PATH" WEB_HOST="deploy@test-host" KEY="/tmp/test-key" sh "$PUSH_SH" put
) >/dev/null 2>&1 || rc=$?
cat > "$TMP_ROOT/expected-rsync-put1.log" <<'EOF'
-rt
--chmod=D755,F644
--delay-updates
-e
ssh -i /tmp/test-key -o BatchMode=yes -o ConnectTimeout=10
put/
deploy@test-host:
EOF
if [ "$rc" -eq 0 ] && cmp -s -- "$RSYNC_LOG" "$TMP_ROOT/expected-rsync-put1.log"; then
  PASS=$((PASS + 1))
else
  printf 'FAIL [push.sh legacy 1-arg folder named put]: rc=%s\n' "$rc" >&2
  FAIL=$((FAIL + 1))
fi

rm -f -- "$RSYNC_LOG"
rc=0
(
  cd "$PUT_DIR_CWD"
  PATH="$STUB_BIN:$PATH" WEB_HOST="deploy@test-host" KEY="/tmp/test-key" sh "$PUSH_SH" put eink
) >/dev/null 2>&1 || rc=$?
cat > "$TMP_ROOT/expected-rsync-put2.log" <<'EOF'
-rt
--chmod=D755,F644
--delay-updates
-e
ssh -i /tmp/test-key -o BatchMode=yes -o ConnectTimeout=10
put/
deploy@test-host:eink/
EOF
if [ "$rc" -eq 0 ] && cmp -s -- "$RSYNC_LOG" "$TMP_ROOT/expected-rsync-put2.log"; then
  PASS=$((PASS + 1))
else
  printf 'FAIL [push.sh legacy 2-arg folder named put]: rc=%s\n' "$rc" >&2
  FAIL=$((FAIL + 1))
fi

# Even when a local folder named `put` exists, 3-arg `push.sh put <file> <name>` uses put mode.
rm -f -- "$SSH_LOG"
rc=0
(
  cd "$PUT_DIR_CWD"
  PATH="$STUB_BIN:$PATH" WEB_HOST="deploy@test-host" KEY="/tmp/test-key" \
    sh "$PUSH_SH" put "$PAYLOAD_V2" "index.html"
) >/dev/null 2>&1 || rc=$?
if [ "$rc" -eq 0 ] && [ -e "$SSH_LOG" ] && cmp -s -- "$SITE/index.html" "$PAYLOAD_V2"; then
  PASS=$((PASS + 1))
else
  printf 'FAIL [push.sh 3-arg put mode when ./put dir exists]: rc=%s\n' "$rc" >&2
  FAIL=$((FAIL + 1))
fi

# Verify a local file literally named `-` is read as a file, not stdin.
DASH_CWD="$TMP_ROOT/cwd-dash"
mkdir -p -- "$DASH_CWD"
printf 'dash-file-bytes\n' > "$DASH_CWD/-"
rm -f -- "$SSH_LOG"
rc=0
(
  cd "$DASH_CWD"
  PATH="$STUB_BIN:$PATH" WEB_HOST="deploy@test-host" KEY="/tmp/test-key" \
    sh "$PUSH_SH" put "-" "index.html" < /dev/null
) >/dev/null 2>&1 || rc=$?
if [ "$rc" -eq 0 ] && cmp -s -- "$SITE/index.html" "$DASH_CWD/-"; then
  PASS=$((PASS + 1))
else
  printf 'FAIL [push.sh put local file named -]: rc=%s\n' "$rc" >&2
  FAIL=$((FAIL + 1))
fi

assert_no_stray_temps "final stray check"

printf 'test_put_only.sh: %d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
