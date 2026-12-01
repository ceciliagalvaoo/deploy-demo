# helpers shared by the deployment scripts (source this file, do not run it)

# set_env KEY VALUE: set a variable in ./.env (read by docker compose)
set_env() {
  touch .env
  if grep -q "^$1=" .env; then
    sed -i.bak "s/^$1=.*/$1=$2/" .env && rm -f .env.bak
  else
    echo "$1=$2" >> .env
  fi
}

# wait_healthy CONTAINER [TIMEOUT-SECONDS]: wait until the health check of the container reports "healthy"
wait_healthy() {
  local container="$1" timeout="${2:-30}" status
  for _ in $(seq 1 "$timeout"); do
    status="$(docker inspect --format '{{.State.Health.Status}}' "$container" 2>/dev/null || echo none)"
    [ "$status" = healthy ] && return 0
    sleep 1
  done
  return 1
}

# smoke URL [COUNT]: every one of COUNT requests must return HTTP 200
smoke() {
  local url="$1" count="${2:-10}"
  for _ in $(seq 1 "$count"); do
    curl -fsS -m 2 -o /dev/null "$url" || return 1
  done
}
