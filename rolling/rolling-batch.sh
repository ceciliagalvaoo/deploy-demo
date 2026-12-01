#!/usr/bin/env bash
# rolling-batch.sh init <version> | deploy <version> | status | down
# Variant of rolling.sh for Task 4, question 1: replaces BATCH instances at a time
# (max surge = BATCH, max unavailable = 0). Only deploy() differs from rolling.sh.
set -euo pipefail
export MSYS_NO_PATHCONV=1                      # Git Bash on Windows: do not rewrite container paths
cd "$(dirname "$0")"
source ../lib.sh

NET=rolling-net
ROUTER=rolling-router
REPLICAS="${REPLICAS:-4}"
STATE=.state                                   # one line per running instance: "<container> <version>"

render_router() {                              # the router's upstream list = the instances in the state file
  mkdir -p router
  cat > router/default.conf <<'EOF'
server {
  listen 80;
  location / { proxy_pass http://app; }
}
EOF
  { echo "upstream app {"; awk '{ print "  server " $1 ":8080;" }' "$STATE"; echo "}"; } > router/upstream.conf
}

reload_router() {                              # graceful: running requests finish on the old workers
  docker exec "$ROUTER" nginx -t > /dev/null 2>&1
  docker exec "$ROUTER" nginx -s reload > /dev/null 2>&1
}

start_instance() {                             # start_instance <version> → prints the new container's name
  local name="app-$(printf '%04x' "$RANDOM")"
  docker run -d --name "$name" --network "$NET" "demo-app:$1" > /dev/null
  echo "$name"
}

init() {
  local version="${1:?usage: rolling.sh init <version>}" name
  docker network create "$NET" > /dev/null 2>&1 || true
  : > "$STATE"
  for _ in $(seq 1 "$REPLICAS"); do
    name="$(start_instance "$version")"
    wait_healthy "$name" 30 || { echo "!! $name is not healthy" >&2; exit 1; }
    echo "$name $version" >> "$STATE"
  done
  render_router
  docker rm -f "$ROUTER" > /dev/null 2>&1 || true
  docker run -d --name "$ROUTER" --network "$NET" -p 8080:80 \
    -v "$PWD/router:/etc/nginx/conf.d:ro" nginx:1.27-alpine > /dev/null
  echo "started $REPLICAS instances of $version behind http://localhost:8080"
}

deploy() {
  local new="${1:?usage: rolling-batch.sh deploy <version>}" batch="${BATCH:-2}" i old new_name
  local olds=($(awk -v v="$new" '$2 != v { print $1 }' "$STATE"))    # instances that are not yet at the new version

  for ((i = 0; i < ${#olds[@]}; i += batch)); do
    local group=("${olds[@]:i:batch}") news=()
    for old in "${group[@]}"; do news+=("$(start_instance "$new")"); done   # 1. surge: BATCH extra instances
    for new_name in "${news[@]}"; do                                 # 2. wait until all of them are ready
      if ! wait_healthy "$new_name" "${HEALTH_TIMEOUT:-15}"; then
        echo "!! $new_name did not become healthy: the rollout is STOPPED. The remaining old instances keep serving." >&2
        docker rm -f "${news[@]}" > /dev/null
        exit 1
      fi
    done
    cp "$STATE" "$STATE.tmp"                                         # 3. new instances in, old instances out of the router
    for old in "${group[@]}"; do { grep -v "^$old " "$STATE.tmp" || true; } > "$STATE.tmp2"; mv "$STATE.tmp2" "$STATE.tmp"; done
    for new_name in "${news[@]}"; do echo "$new_name $new" >> "$STATE.tmp"; done
    mv "$STATE.tmp" "$STATE"
    render_router
    reload_router
    sleep 1                                                          # 4. let the in-flight requests finish
    docker stop -t 10 "${group[@]}" > /dev/null                      # 5. graceful stop (SIGTERM), then remove
    docker rm "${group[@]}" > /dev/null
    echo "replaced ${group[*]} with ${news[*]} ($new)"
    sleep "${STEP_DELAY:-2}"
  done
  echo "rollout of $new finished"
}

case "${1:-}" in
  init)   shift; init "$@" ;;
  deploy) shift; deploy "$@" ;;
  status) cat "$STATE" ;;
  down)   docker rm -f "$ROUTER" $(awk '{ print $1 }' "$STATE" 2>/dev/null) > /dev/null 2>&1 || true
          docker network rm "$NET" > /dev/null 2>&1 || true
          rm -f "$STATE" ;;
  *)      echo "usage: rolling-batch.sh init <version> | deploy <version> | status | down" >&2; exit 1 ;;
esac
