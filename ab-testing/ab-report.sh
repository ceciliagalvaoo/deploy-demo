#!/usr/bin/env bash
# ab-report.sh: conversion per variant and a significance test, from the router's access log
cd "$(dirname "$0")"
docker compose logs --no-log-prefix router 2>/dev/null \
  | grep -E ' (a|b) /(convert)? [0-9]{3}$' \
  | awk '
    { v = $2; if ($3 == "/") visits[v]++; else conv[v]++ }
    END {
      na = visits["a"]; nb = visits["b"]
      if (na == 0 || nb == 0) { print "not enough data"; exit }
      pa = conv["a"] / na; pb = conv["b"] / nb
      p  = (conv["a"] + conv["b"]) / (na + nb)
      se = sqrt(p * (1 - p) * (1 / na + 1 / nb))
      z  = (se > 0) ? (pb - pa) / se : 0
      printf "variant A: visitors=%-5d conversions=%-4d rate=%.2f%%\n", na, conv["a"], 100 * pa
      printf "variant B: visitors=%-5d conversions=%-4d rate=%.2f%%\n", nb, conv["b"], 100 * pb
      printf "difference (B - A) = %+.2f points, z = %.2f  ->  %s\n", 100 * (pb - pa), z, \
             (z > 1.96 || z < -1.96) ? "SIGNIFICANT at 95 %" : "not significant"
    }'
