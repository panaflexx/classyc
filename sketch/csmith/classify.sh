#!/bin/bash
# classify.sh SEED... — which configurations of a failing Csmith program match gcc.
CS=TEST/csmith/include; S=${TMPDIR:-/tmp}
for n in "$@"; do
  f=sketch/csmith/fail/$n.c
  gcc -O0 -w -I$CS $f -o $S/cl-ref && ref=$(timeout 10 $S/cl-ref)
  line="$n:"
  for o in "-O0" "-O1" "-O2" "-O3" "-O2 -fno-midopt" "-O3 -fno-midopt" "-O2 -ei"; do
    out=$(timeout 30 ./bin/classyc -w -I$CS $o $f $( [[ $o == *-ei* ]] || echo -eg) 2>/dev/null | tail -1)
    if [ "$out" == "$ref" ]; then r=ok; elif [ -z "$out" ]; then r=HANG; else r=BAD; fi
    line="$line [$o $r]"
  done
  echo "$line"
done
