#!/bin/sh
# Usage: sh sketch/bench-str/run.sh path/to/classyc [runs]
CC=${1:-./bin/classyc}; RUNS=${2:-3}; D=$(dirname "$0")
for b in "$D"/b*.cy "$D"/t*.cy; do
  for r in $(seq "$RUNS"); do "$CC" -I include -I "$D" -O2 "$b" -eg 2>&1 | grep -v warning; done
done
