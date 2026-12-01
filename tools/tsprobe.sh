#!/usr/bin/env bash
# tsprobe.sh URL N DELAY: like probe.sh, but every line starts with the epoch time when the request was sent
URL="$1"; N="$2"; DELAY="$3"
for _ in $(seq 1 "$N"); do
  t=$(date +%s.%N)
  echo "$t $(curl -s -m 2 -w ' %{http_code} %{time_total}' "$URL" 2>/dev/null)"
  sleep "$DELAY"
done
