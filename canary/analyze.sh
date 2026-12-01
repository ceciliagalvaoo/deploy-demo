#!/usr/bin/env bash
# analyze.sh: requests and error rate per pool, from the router's access log
cd "$(dirname "$0")"
docker compose logs --no-log-prefix router 2>/dev/null \
  | grep -E ' (stable|canary) [0-9]{3}$' \
  | awk '{ total[$2]++; if ($3 >= 500) errors[$2]++ }
         END { for (p in total)
                 printf "%-7s requests=%-5d errors=%-4d error_rate=%.1f%%\n", p, total[p], errors[p] + 0, 100 * errors[p] / total[p] }'
