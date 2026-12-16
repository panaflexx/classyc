#!/bin/bash
# bisect-pass.sh SEED "OPTS" — which single MIR_GEN_SKIP pass makes a failing
# Csmith program (sketch/csmith/fail/SEED.c) match gcc again.
CS=TEST/csmith/include; S=${TMPDIR:-/tmp}; n=$1; o=$2
f=sketch/csmith/fail/$n.c
gcc -O0 -w -I$CS $f -o $S/bp-ref.$n && ref=$(timeout 10 $S/bp-ref.$n)
fix=""
for p in clone_bbs gvn copy_prop dse licm pressure_relief ssa_combine jump_opt coalesce combine; do
  out=$(MIR_GEN_SKIP=$p timeout 30 ./bin/classyc -w -I$CS $o $f -eg 2>/dev/null | tail -1)
  [ "$out" == "$ref" ] && fix="$fix $p"
done
echo "$n $o: fixed by skipping:${fix:- none}"
