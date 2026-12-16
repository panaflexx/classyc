#!/bin/sh
# newdocs/check.sh — compile and run every documentation snippet and compare
# its output with the recorded one.
#
#   sh newdocs/check.sh            check every snippet
#   sh newdocs/check.sh --record   (re)write the .out files from the current compiler
#   sh newdocs/check.sh NAME...    check only these snippets (basename, no .cy)
#
# A snippet may give extra compiler flags on a line `// FLAGS: ...` and an
# expected exit status on `// EXIT: n` (default 0).  Compiler diagnostics are
# part of the recorded output, so a new warning shows up as a difference.
# Memory: every program runs with CY_MEM_STATS=check, so one that leaves a
# String, dict or `new` object alive at exit fails (exit 70) unless it says
# `MEM-ALIVE: reason` in a comment (a deliberate leak).
# Run from the repository root.

CLASSYC=${CLASSYC:-./bin/classyc}
DIR=$(dirname "$0")/snippets
record=0
[ "$1" = "--record" ] && { record=1; shift; }

if [ $# -gt 0 ]; then
  files=""; for n in "$@"; do files="$files $DIR/$n.cy"; done
else
  files=$(ls "$DIR"/*.cy)
fi

pass=0; fail=0
for f in $files; do
  name=$(basename "$f" .cy)
  flags=$(sed -n 's|^// FLAGS: *||p' "$f" | head -1)
  want_exit=$(sed -n 's|^// EXIT: *||p' "$f" | head -1)
  [ -n "$want_exit" ] || want_exit=0
  mem=check; grep -q 'MEM-ALIVE:' "$f" && mem=
  out=$(CY_MEM_STATS=$mem timeout 60 $CLASSYC -I include $flags "$f" -eg 2>&1)
  status=$?
  # the snippet path in diagnostics: keep it stable
  out=$(printf '%s\n' "$out" | sed "s|$DIR/||g")
  if [ $record -eq 1 ]; then
    printf '%s\n' "$out" > "$DIR/$name.out"
    printf 'recorded %-28s exit %d\n' "$name" "$status"
    continue
  fi
  if [ "$status" = "$want_exit" ] && printf '%s\n' "$out" | cmp -s - "$DIR/$name.out"; then
    pass=$((pass + 1))
  else
    fail=$((fail + 1))
    printf 'FAIL %s (exit %d, want %s)\n' "$name" "$status" "$want_exit"
    printf '%s\n' "$out" | diff "$DIR/$name.out" - | head -20
  fi
done
[ $record -eq 1 ] && exit 0
printf 'snippets: %d passed, %d failed\n' "$pass" "$fail"
exit $fail
