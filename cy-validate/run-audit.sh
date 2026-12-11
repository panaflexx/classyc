#!/bin/bash
# run-audit.sh — test midopt's facts by running programs with -fmidopt-audit.
#
# midopt removes a null, bounds, division or shift check only where it has
# proved a fact ("p is non-null here", "i is in [0,7] here").  A wrong fact
# shows up only when a program reaches that check with a bad value, so the
# test suites rarely see one.  Under -fmidopt-audit every read of a local
# that midopt holds a fact about checks the fact at run time and prints
#
#     MIDOPT-AUDIT file:line: claimed [lo,hi], is v
#
# (or a null/non-null claim) the first time it fails.  The program carries
# on.  Any report is a midopt soundness bug, on any program that runs at all,
# so this runs every program the repo has:
#   cy-validate/val-*.cy, examples/*.cy, cy-testhard/*.cy, bugs/*.cy and
#   MIR's C tests (ext/mir/c-tests/*/*.c).
# Programs that fail on their own still count: only the reports matter.
#
# Usage:  bash cy-validate/run-audit.sh [path/to/classyc] [files...]
#         (from the repo root; files default to the corpora above)
# Exit status: the number of programs with reports.

C="${1:-./bin/classyc}"
[ $# -gt 0 ] && shift
OUT="${TMPDIR:-/tmp}/run-audit.$$"
mkdir -p "$OUT"
export C OUT

one() {
    f="$1"
    req=$(sed -n '1,5p' "$f" | sed -n 's|.*REQUIRES:\([^*]*\)\*/.*|\1|p')
    key=$(echo "$f" | tr '/.' '__')
    timeout 60 $C -w -I include $req -fmidopt-audit "$f" -eg < /dev/null > /dev/null 2> "$OUT/$key.err"
    if grep -q '^MIDOPT-AUDIT' "$OUT/$key.err"; then
        echo "  FAIL  $f"
        grep '^MIDOPT-AUDIT' "$OUT/$key.err" | sed 's/^/          /'
        touch "$OUT/$key.bad"
    fi
}
export -f one

if [ $# -gt 0 ]; then
    printf '%s\n' "$@"
else
    # network / server programs wait for a peer: leave them out
    ls cy-validate/val-*.cy examples/*.cy cy-testhard/*.cy bugs/*.cy \
       ext/mir/c-tests/*/*.c 2>/dev/null \
        | grep -v -e webmain.cy -e http-serve -e classy-curl -e classy-fetch
fi > "$OUT/list"
N=$(wc -l < "$OUT/list")
xargs -P "$(nproc 2>/dev/null || echo 4)" -I{} bash -c 'one "$1" 2>/dev/null' _ {} < "$OUT/list"
BAD=$(ls "$OUT"/*.bad 2>/dev/null | wc -l)
rm -rf "$OUT"
printf "  audited programs: %d, with reports: %d\n" "$N" "$BAD"
exit "$BAD"
