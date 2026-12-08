#!/bin/bash
# usage: sketch/oop-anytests.sh [OUTDIR]  — run every Any-related test, save stdout+rc per test (diff two OUTDIRs to compare builds)
out=${1:-/tmp/oop-anytests}; mkdir -p $out
cd "$(dirname "$0")/.."
for f in cy-validate/val-012*.cy cy-validate/val-013*.cy cy-validate/val-014*.cy cy-validate/val-059*.cy \
         cy-validate/val-060*.cy cy-validate/val-061*.cy cy-validate/val-062*.cy \
         examples/test-any.cy examples/test-any-arena.cy examples/test-any-implicit.cy \
         examples/test-asit-anyt.cy examples/test-interface.cy \
         sketch/oop-1a-itab.cy sketch/oop-1b-ref.cy sketch/oop-1b-ref-compat.cy sketch/oop-1c-direct-slots.cy sketch/oop-2a-typeinfo.cy sketch/oop-2b-exceptions.cy sketch/oop-2c-json.cy sketch/oop-3a-inherit.cy sketch/oop-3b-virtual.cy sketch/oop-3c-typetests.cy \
         cy-testhard/cy-097.cy cy-testhard/cy-111.cy cy-testhard/cy-130.cy; do
  b=$(basename $f .cy)
  timeout 60 ./bin/classyc -g -I include $f -eg > $out/$b.out 2>&1 </dev/null; echo "rc=$?" >> $out/$b.out
  printf '%-32s %s\n' $b "$(tail -1 $out/$b.out) $(grep -cE 'FAIL' $out/$b.out) FAIL-lines"
done
