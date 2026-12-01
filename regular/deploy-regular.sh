#!/usr/bin/env bash
# deploy-regular.sh <version> [test|prod]
set -euo pipefail
cd "$(dirname "$0")"
source ../lib.sh

NEW="${1:?usage: deploy-regular.sh <version> [test|prod]}"
ENVNAME="${2:-prod}"
if [ "$ENVNAME" = test ]; then export PORT=8081; else export PORT=8080; fi
PROJECT="lendit-$ENVNAME"                # the Compose project = the environment
STATE=".deployed-$ENVNAME"               # the deployment record
PREVIOUS="$(cat "$STATE" 2>/dev/null || true)"

echo "[$ENVNAME] deploying $NEW (currently: ${PREVIOUS:-nothing})"
VERSION="$NEW" docker compose -p "$PROJECT" up -d      # Compose stops the old container and starts the new one

if wait_healthy "$(docker compose -p "$PROJECT" ps -q app)" 30 && smoke "http://localhost:$PORT/" 10; then
  echo "$NEW" > "$STATE"
  echo "[$ENVNAME] $NEW is live on http://localhost:$PORT"
else
  echo "[$ENVNAME] verification FAILED for $NEW" >&2
  if [ -n "$PREVIOUS" ]; then
    echo "[$ENVNAME] rolling back to $PREVIOUS" >&2
    VERSION="$PREVIOUS" docker compose -p "$PROJECT" up -d
  fi
  exit 1
fi
