#!/bin/sh
# run-diag.sh — check the compiler's warnings, line by line.
#
# Each cy-validate/diag/*.c (or .cy) marks every line that should draw a
# warning or error with a `WARN` comment:
#
#     g += *p;      /* WARN */
#
# The file is compiled (not run).  It passes when the set of lines with a
# diagnostic is exactly the set of marked lines: a diagnostic on an unmarked
# line is a false positive, a marked line without one is a missed bug.
#
# Usage:  sh cy-validate/run-diag.sh [path/to/classyc]   (from the repo root)

CLASSYC="${1:-./bin/classyc}"
DIR="$(dirname "$0")/diag"
TMP="${TMPDIR:-/tmp}/run-diag.$$"
mkdir -p "$TMP"
PASS=0
FAIL=0

for f in "$DIR"/*.c "$DIR"/*.cy; do
    [ -f "$f" ] || continue
    name=$(basename "$f")
    base=$(basename "$f" | sed 's/\.[^.]*$//')
    $CLASSYC -I include "$f" -S -o "$TMP/out.mir" > "$TMP/diag.txt" 2>&1
    # comm needs lexical order (sort -n breaks it once lines pass 99)
    grep -n 'WARN \*/' "$f" | cut -d: -f1 | sort -u > "$TMP/want.txt"
    grep -E "^[^:]*$base\.[a-z]+:[0-9]+:[0-9]+: (warning|error) --" "$TMP/diag.txt" \
        | cut -d: -f2 | sort -u > "$TMP/got.txt"
    if cmp -s "$TMP/want.txt" "$TMP/got.txt"; then
        printf "  PASS  %s\n" "$name"
        PASS=$((PASS + 1))
    else
        printf "  FAIL  %s\n" "$name"
        comm -23 "$TMP/want.txt" "$TMP/got.txt" | sed 's/^/          missed: line /'
        comm -13 "$TMP/want.txt" "$TMP/got.txt" | while read l; do
            grep -E "$base\.[a-z]+:$l:" "$TMP/diag.txt" | head -1 | sed 's/^/          false:  /'
        done
        FAIL=$((FAIL + 1))
    fi
done
rm -rf "$TMP"
printf "  diagnostic files: %d passed, %d failed\n" "$PASS" "$FAIL"
exit $FAIL
