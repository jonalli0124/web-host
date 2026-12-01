#!/bin/sh
# Health check, run from any box that can reach the site (a cron job or a monitor). Prints one line per check
# and exits 1 if any fails.
#   check.sh https://<site> [path-to-check-freshness] [max-age-minutes]
#   check.sh https://<site> /eink/current.png 150
# A fourth argument sets the minimum days the TLS certificate must have left (default 14). 0 skips the expiry check:
# use it with `tls internal`, whose certificates last about 12 hours and renew themselves.
#   check.sh https://<site> "" 150 0
set -u
URL="${1:?usage: check.sh https://<site> [path] [max-age-minutes] [min-cert-days]}"
FRESH_PATH="${2:-}"
MAX_AGE_MIN="${3:-150}"
MIN_CERT_DAYS="${4:-14}"
case "$MIN_CERT_DAYS" in
  ''|*[!0-9]*) echo "FAIL min-cert-days must be a whole number of days"; exit 1;;
esac
fail=0

code=$(curl -s -o /dev/null -w '%{http_code}' --max-time 15 "$URL/")
if [ "$code" = 200 ]; then echo "OK   site answers ($code)"; else echo "FAIL site answers ($code)"; fail=1; fi

host=$(echo "$URL" | sed -E 's#^https://([^/:]+).*#\1#')
if [ "$MIN_CERT_DAYS" -eq 0 ]; then
  echo "SKIP TLS expiry (min-cert-days is 0)"
else
  end=$(echo | openssl s_client -servername "$host" -connect "$host:443" 2>/dev/null | openssl x509 -noout -enddate 2>/dev/null | cut -d= -f2)
  if [ -n "$end" ]; then
    days=$(( ($(date -d "$end" +%s) - $(date +%s)) / 86400 ))
    if [ "$days" -ge "$MIN_CERT_DAYS" ]; then echo "OK   TLS certificate valid $days more days"; else echo "FAIL TLS certificate expires in $days days"; fail=1; fi
  else
    echo "FAIL TLS certificate unreadable"; fail=1
  fi
fi

if [ -n "$FRESH_PATH" ]; then
  lm=$(curl -sI --max-time 15 "$URL$FRESH_PATH" | tr -d '\r' | sed -n 's/^[Ll]ast-[Mm]odified: //p')
  if [ -n "$lm" ]; then
    age=$(( ($(date +%s) - $(date -d "$lm" +%s)) / 60 ))
    if [ "$age" -le "$MAX_AGE_MIN" ]; then echo "OK   $FRESH_PATH is $age min old"; else echo "FAIL $FRESH_PATH is $age min old (over $MAX_AGE_MIN)"; fail=1; fi
  else
    echo "FAIL $FRESH_PATH has no Last-Modified"; fail=1
  fi
fi
exit $fail
