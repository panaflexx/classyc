#!/bin/bash
# find-func.sh SEED "OPTS" PASS — which function, given PASS while every other
# function skips it, still breaks a failing Csmith program.
CS=TEST/csmith/include; S=${TMPDIR:-/tmp}; n=$1; o=$2; pass=$3
f=sketch/csmith/fail/$n.c
gcc -O0 -w -I$CS $f -o $S/ff-ref.$n && ref=$(timeout 10 $S/ff-ref.$n)
./bin/classyc -w -I$CS $o $f -S -o $S/ff.$n.mir
for fn in $(grep -oE '^[A-Za-z_0-9]+:'$'\t''func' $S/ff.$n.mir | cut -d: -f1); do
  out=$(MIR_GEN_SKIP=$pass MIR_GEN_SKIP_EXCEPT=$fn timeout 30 ./bin/classyc -w -I$CS $o $f -eg 2>/dev/null | tail -1)
  [ "$out" != "$ref" ] && echo "$n: $pass in $fn breaks it"
done
