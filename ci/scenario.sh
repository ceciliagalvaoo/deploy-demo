#!/usr/bin/env bash
# ci/scenario.sh <blue-green|rolling|canary-abort>
set -euo pipefail
cd "$(dirname "$0")/.."
SCENARIO="${1:?usage: ci/scenario.sh <blue-green|rolling|canary-abort>}"
LOG="ci/probe-$SCENARIO.log"
PROBE_N="${PROBE_N:-600}"

cleanup() {
  (cd blue-green && docker compose down -v 2>/dev/null) || true
  (cd canary     && docker compose down -v 2>/dev/null) || true
  (cd rolling    && ./rolling.sh down 2>/dev/null)      || true
}
trap cleanup EXIT

assert_no_errors() {
  local errors
  errors="$(grep -cE ' (000|5[0-9][0-9])$' "$LOG" || true)"
  echo "requests=$(wc -l < "$LOG")  failed=$errors"
  [ "$errors" -eq 0 ] || { echo "FAILED: $errors requests failed during the deployment" >&2; exit 1; }
}

assert_final_version() {      # the last answers must come from the expected version
  tail -n 5 "$LOG" | grep -q "^$1 " || { echo "FAILED: the final version is not $1" >&2; exit 1; }
}

run_with_traffic() {          # run_with_traffic <command...>: probe in the background while the command runs
  PROBE_LOG="$LOG" ./probe.sh http://localhost:8080/ "$PROBE_N" 0.1 > /dev/null &
  local probe=$!
  sleep 3
  "$@"
  sleep 3
  kill "$probe" 2>/dev/null || true
  wait "$probe" 2>/dev/null || true
}

case "$SCENARIO" in
  blue-green)
    (cd blue-green
     printf 'BLUE_VERSION=1.0.0\nGREEN_VERSION=1.0.0\n' > .env
     ./switch.sh blue
     docker compose up -d --wait)
    run_with_traffic bash -c 'cd blue-green && ./deploy-bluegreen.sh 2.0.0'
    assert_no_errors
    assert_final_version 2.0.0
    ;;
  rolling)
    (cd rolling && ./rolling.sh init 1.0.0)
    run_with_traffic bash -c 'cd rolling && ./rolling.sh deploy 2.0.0'
    assert_no_errors
    assert_final_version 2.0.0
    ;;
  canary-abort)
    (cd canary
     printf 'STABLE_VERSION=1.0.0\nCANARY_VERSION=1.0.0\n' > .env
     ./set-canary.sh 0
     docker compose up -d --wait)
    if (cd canary && ./canary-rollout.sh 2.2.0-flaky); then
      echo "FAILED: the flaky canary was promoted" >&2; exit 1
    fi
    echo "OK: the rollout of the flaky version was aborted"
    PROBE_LOG="$LOG" ./probe.sh http://localhost:8080/ 50 0.05 > /dev/null
    if grep -q '^2\.2\.0' "$LOG"; then
      echo "FAILED: users still receive the flaky version" >&2; exit 1
    fi
    ;;
  *) echo "unknown scenario: $SCENARIO" >&2; exit 1 ;;
esac

echo "scenario $SCENARIO: PASSED"
