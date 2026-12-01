#!/usr/bin/env bash
# canary-rollout.sh <version>
set -euo pipefail
cd "$(dirname "$0")"
source ../lib.sh

NEW="${1:?usage: canary-rollout.sh <version>}"
STEPS="${STEPS:-5 25 50 100}"                  # shares of the traffic, in percent
REQUESTS="${REQUESTS:-400}"                    # requests sent in every step
MAX_ERROR_RATE="${MAX_ERROR_RATE:-2}"          # limit, in percent

pool_lines() { docker compose logs --no-log-prefix router 2>/dev/null | grep -E ' (stable|canary) [0-9]{3}$' || true; }   # || true: an empty log is not an error

echo "1) deploying the canary $NEW with 0 % of the traffic"
./set-canary.sh 0 > /dev/null
set_env CANARY_VERSION "$NEW"
docker compose up -d --no-deps canary
if ! wait_healthy "$(docker compose ps -q canary)" 30; then
  echo "!! the canary is not healthy: aborting" >&2
  exit 1
fi

for PCT in $STEPS; do
  echo "2) the canary receives ${PCT} % of the traffic"
  ./set-canary.sh "$PCT" > /dev/null
  BEFORE="$(pool_lines | wc -l)"
  ../probe.sh http://localhost:8080/ "$REQUESTS" 0.02 > /dev/null

  RATE="$(pool_lines | tail -n +"$((BEFORE + 1))" \
    | awk '$2 == "canary" { t++; if ($3 >= 500) e++ } END { if (t == 0) print 0; else printf "%.1f", 100 * e / t }')"
  echo "   canary error rate: ${RATE} %   (limit: ${MAX_ERROR_RATE} %)"

  if awk -v r="$RATE" -v m="$MAX_ERROR_RATE" 'BEGIN { exit !(r > m) }'; then
    echo "!! the canary is not healthy: ROLLING BACK (all the traffic to stable)" >&2
    ./set-canary.sh 0 > /dev/null
    exit 1
  fi
done

echo "3) promoting: upgrading stable to $NEW while the canary serves everything"
set_env STABLE_VERSION "$NEW"
docker compose up -d --no-deps stable
wait_healthy "$(docker compose ps -q stable)" 30
./set-canary.sh 0 > /dev/null
echo "done: stable and canary both run $NEW, all the traffic goes to stable"
