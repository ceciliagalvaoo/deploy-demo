#!/usr/bin/env bash
# set-canary.sh <0-100>: send that percentage of the requests to the canary
set -euo pipefail
cd "$(dirname "$0")"
PCT="${1:?usage: set-canary.sh <0-100>}"

if   [ "$PCT" -le 0 ];   then SPLIT='* stable;'
elif [ "$PCT" -ge 100 ]; then SPLIT='* canary;'
else                          SPLIT="${PCT}% canary; * stable;"
fi

mkdir -p router
cat > router/default.conf <<EOF
log_format pools '\$time_iso8601 \$pool \$status';

upstream stable { server stable:8080; }
upstream canary { server canary:8080; }

split_clients "\${request_id}" \$pool { ${SPLIT} }

server {
  listen 80;
  access_log /var/log/nginx/access.log pools;
  location / { proxy_pass http://\$pool; }
}
EOF

if [ -n "$(docker compose ps -q router 2>/dev/null)" ]; then
  docker compose exec -T router nginx -t
  docker compose exec -T router nginx -s reload
fi
echo "canary share: ${PCT} %"
