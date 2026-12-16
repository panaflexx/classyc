#!/bin/bash
# run-csmith.sh — differential testing of ClassyC against gcc on Csmith programs.
#
# Usage (repo root): bash sketch/csmith/run-csmith.sh FIRST_SEED COUNT [JOBS]
# For each seed: generate with Csmith, take gcc -O0's checksum as the
# reference, compare ClassyC -O0/-O2/-O3 (JIT, -eg) and -O2 -fmidopt-audit.
# Failing programs are kept in sketch/csmith/fail/<seed>.c with a .log.
CS=/home/rdavenpo/src/classyc/TEST/csmith
C=${C:-./bin/classyc}
FIRST=$1; COUNT=$2; JOBS=${3:-8}
OUTD=sketch/csmith/fail
TMP=${TMPDIR:-/tmp}/csmith.$$
mkdir -p $OUTD $TMP
export CS C OUTD TMP

one() {
  s=$1; d=$TMP/$s; mkdir -p $d
  $CS/bin/csmith --seed $s ${CSMITH_OPTS} -o $d/t.c 2>/dev/null || { rm -rf $d; return; }
  gcc -O0 -w -I$CS/include $d/t.c -o $d/ref 2>/dev/null || { echo "$s gcc-compile-fail"; rm -rf $d; return; }
  timeout 10 $d/ref > $d/ref.out 2>&1; rc=$?
  if [ $rc -ne 0 ]; then echo "$s skip(gcc rc=$rc)"; rm -rf $d; return; fi
  bad=""
  for o in "-O0" "-O2" "-O3" "-O2 -fmidopt-audit"; do
    timeout 60 $C -w -I$CS/include $o $d/t.c -eg > $d/c.out 2> $d/c.err; rc=$?
    if [ $rc -ne 0 ] || ! cmp -s $d/ref.out $d/c.out || grep -q MIDOPT-AUDIT $d/c.err; then
      bad="$bad [$o rc=$rc]"
      { echo "== $o rc=$rc"; head -c 600 $d/c.err; diff $d/ref.out $d/c.out | head -4; } >> $d/log
    fi
  done
  if [ -n "$bad" ]; then echo "$s FAIL$bad"; cp $d/t.c $OUTD/$s.c; cp $d/log $OUTD/$s.log; fi
  rm -rf $d
}
export -f one
seq $FIRST $((FIRST + COUNT - 1)) | xargs -P $JOBS -I{} bash -c 'one {}'
rm -rf $TMP
