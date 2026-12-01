#!/usr/bin/env bash
# deploy-bluegreen.sh <version>
set -euo pipefail
cd "$(dirname "$0")"
source ../lib.sh

NEW="${1:?usage: deploy-bluegreen.sh <version>}"
LIVE="$(cat .live 2>/dev/null || echo blue)"
if [ "$LIVE" = blue ]; then IDLE=green; PORT=8092; else IDLE=blue; PORT=8091; fi
KEY="$(echo "$IDLE" | tr 'a-z' 'A-Z')_VERSION"

echo "live: $LIVE   idle: $IDLE   deploying $NEW to $IDLE"
set_env "$KEY" "$NEW"
docker compose up -d --no-deps "$IDLE"                       # 1. deploy to the idle environment

if ! wait_healthy "$(docker compose ps -q "$IDLE")" 30; then # 2. is it ready?
  echo "!! $IDLE did not become healthy. Nothing was switched: $LIVE is still live." >&2
  exit 1
fi
if ! smoke "http://localhost:$PORT/" 10; then                # 3. test it directly, without the router
  echo "!! smoke test of $IDLE failed. Nothing was switched: $LIVE is still live." >&2
  exit 1
fi

./switch.sh "$IDLE"                                          # 4. the switch
echo "rollback is one command:  ./switch.sh $LIVE"
