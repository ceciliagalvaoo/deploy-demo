#!/usr/bin/env bash
# simulate-users.sh [users] [conversion-%-of-A] [conversion-%-of-B]
USERS="${1:-1500}"
RATE_A="${2:-10}"
RATE_B="${3:-14}"

for _ in $(seq 1 "$USERS"); do
  JAR="$(mktemp)"
  BODY="$(curl -s -m 2 -c "$JAR" -b "$JAR" http://localhost:8080/)"     # visit: the router assigns a variant
  VARIANT="$(echo "$BODY" | awk '{ print $3 }')"
  RATE="$RATE_A"; [ "$VARIANT" = "B" ] && RATE="$RATE_B"
  if [ $((RANDOM % 100)) -lt "$RATE" ]; then
    curl -s -m 2 -o /dev/null -c "$JAR" -b "$JAR" http://localhost:8080/convert   # the user "buys"
  fi
  rm -f "$JAR"
done
echo "simulated $USERS users"
