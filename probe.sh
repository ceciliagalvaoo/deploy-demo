#!/usr/bin/env bash
# probe.sh [url] [requests] [delay-seconds]
# Output per request:  <version> <host> <variant> <status>     ("<status>" alone = no answer, 000)
URL="${1:-http://localhost:8080/}"
N="${2:-100}"
DELAY="${3:-0.1}"
LOG="${PROBE_LOG:-probe.log}"
: > "$LOG"

for _ in $(seq 1 "$N"); do
  curl -s -m 2 -w ' %{http_code}\n' "$URL" 2>/dev/null | tee -a "$LOG" || true
  sleep "$DELAY"
done

echo "--- summary (version variant status) ---"
awk 'NF == 1 { print "unreachable", $1; next } { print $1, (NF >= 4 ? $3 : "-"), $NF }' "$LOG" | sort | uniq -c | sort -rn
