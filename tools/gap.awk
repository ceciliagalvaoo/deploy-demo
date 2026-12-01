# gap: time from the last OK answer before the first failure to the first OK answer after the last failure
{ ok = ($(NF-1) == 200) }
!ok { if (!f) { first = $1; lastok_before = prev_ok } f = 1; lastfail = $1; fails++ }
ok && f && !after_set && $1 > lastfail { firstok_after = $1; after_set = 1 }
ok { prev_ok = $1 }
END { if (!f) { print "no failed requests"; exit }
      printf "failed requests=%d  last OK before=%.3f  first OK after=%.3f  gap=%.2f s\n", fails, lastok_before, firstok_after, firstok_after - lastok_before }
