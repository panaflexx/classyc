#!/bin/bash
# usage: sketch/ei-threads/stress.sh [runs]
# Threaded programs under the interpreter (-ei) and lazy generation (-el),
# each run several times: before the fix these crashed, hung or reported
# "undeclared reg" most runs (validate itself only runs -eg).
cd "$(dirname "$0")/../.."
n=${1:-10}
for f in sketch/ei-threads/plain.c cy-validate/val-076-string-refcount.cy \
         cy-validate/val-054-tls.cy cy-validate/val-055-tls-arena.cy; do
  for m in -ei -el; do
    ok=0
    for i in $(seq "$n"); do
      timeout 120 ./bin/classyc -I include "$f" $m > /dev/null 2>&1 < /dev/null && ok=$((ok+1))
    done
    printf '%-45s %s %d/%d\n' "$(basename "$f")" "$m" "$ok" "$n"
  done
done
