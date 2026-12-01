#!/usr/bin/env bash
# switch.sh <blue|green>: send all the traffic to one environment
set -euo pipefail
cd "$(dirname "$0")"
TARGET="${1:?usage: switch.sh blue|green}"

mkdir -p router
cat > router/default.conf <<EOF
upstream live { server ${TARGET}:8080; }

server {
  listen 80;
  location / { proxy_pass http://live; }
}
EOF

if [ -n "$(docker compose ps -q router 2>/dev/null)" ]; then
  docker compose exec -T router nginx -t
  docker compose exec -T router nginx -s reload
fi
echo "$TARGET" > .live
echo "live environment: $TARGET"
