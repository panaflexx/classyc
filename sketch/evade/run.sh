#!/bin/sh
# run.sh — try to get bugs past ClassyC's checks.  Each sketch/evade/*.cy holds
# one deliberate bug, marked /* BUG */ (o* = ownership, m* = midopt).  For each
# program, what each line of defence did:
#   compile  messages from classyc, and whether one lands on a BUG line
#   run      JIT with -fmidopt-audit and CY_MEM_STATS=check: CAUGHT (a run-time
#            check threw), REACHED (the bad operation ran), MIDOPT-AUDIT (midopt
#            removed a check on a false claim), LEAK (exit 70), or a signal
#   heap     the AOT build with libasan preloaded (see memdesign/aot-valgrind.sh)
# and a verdict: compile / runtime / leak-check / heap-only / ESCAPED.
# f* files are correct programs (FALSE-POSITIVE PROBE): verdict quiet when
# they compile without a message and run clean, else FALSE-POSITIVE.
# Usage: [EXTRA="-fobject-guards"] sh sketch/evade/run.sh [files...]   (from the repo root)
CLASSYC=./bin/classyc
OUT="${TMPDIR:-/tmp}/evade.$$"; mkdir -p "$OUT"
ASAN_LIB="$(gcc -print-file-name=libasan.so)"
[ $# -gt 0 ] || set -- sketch/evade/*.cy
printf "%-28s %-26s %-30s %-10s %s\n" FILE COMPILE RUN HEAP VERDICT
for f in "$@"; do
    b=$(basename "$f" .cy)
    flags="$(head -3 "$f" | sed -n 's|.*REQUIRES: *\([^*]*\)\*/.*|\1|p') $EXTRA"
    bug=$(grep -n 'BUG' "$f" | cut -d: -f1 | tr '\n' ' ')
    $CLASSYC -I include $flags "$f" -c -o "$OUT/$b.bmir" > "$OUT/$b.diag" 2>&1
    crc=$?
    hits=""
    for l in $bug; do grep -qE "$b\.cy:$l:[0-9]+: (error|warning)" "$OUT/$b.diag" && hits="$hits $l"; done
    nerr=$(grep -c ' error -- ' "$OUT/$b.diag"); nwarn=$(grep -c ' warning -- ' "$OUT/$b.diag")
    if [ -n "$hits" ]; then comp="BUG line:$hits"; else comp="${nerr}e ${nwarn}w (not on BUG)"; fi
    [ "$nerr" = 0 ] && [ "$nwarn" = 0 ] && comp="silent"
    run=-; heap=-
    if [ $crc -eq 0 ] && [ "$nerr" = 0 ]; then
        CY_MEM_STATS=check timeout 20 $CLASSYC -g -fmidopt-audit -I include $flags "$f" -eg > "$OUT/$b.out" 2>&1
        rrc=$?
        run=""
        grep -q 'MIDOPT-AUDIT' "$OUT/$b.out" && run="AUDIT! "
        grep -q '^CAUGHT' "$OUT/$b.out" && run="${run}CAUGHT "
        grep -q '^REACHED' "$OUT/$b.out" && run="${run}REACHED "
        grep -qi 'unhandled\|uncaught' "$OUT/$b.out" && run="${run}threw "
        [ $rrc -eq 70 ] && run="${run}LEAK "
        [ $rrc -gt 128 ] && run="${run}sig$((rrc - 128)) "
        [ -z "$run" ] && run="exit $rrc"
        if ./classyc-aot.sh -I include $flags "$f" -o "$OUT/$b" > "$OUT/$b.build" 2>&1; then
            LD_PRELOAD="$ASAN_LIB" ASAN_OPTIONS=detect_leaks=0:verify_asan_link_order=0:max_free_fill_size=65536:free_fill_byte=190:exitcode=99 \
                timeout 20 "$OUT/$b" > "$OUT/$b.aot" 2> "$OUT/$b.asan"
            if grep -q 'AddressSanitizer' "$OUT/$b.asan"; then
                heap=$(grep -o 'AddressSanitizer: [a-z-]*' "$OUT/$b.asan" | head -1 | cut -d' ' -f2)
            else heap=clean; fi
        else heap=nobuild; fi
    fi
    case "$b" in f*)
        if [ "$comp" = silent ] && [ "$run" = "exit 0" ]; then v=quiet; else v=FALSE-POSITIVE; fi
        printf "%-28s %-26s %-30s %-10s %s\n" "$b" "$comp" "$run" "$heap" "$v"; continue ;;
    esac
    case "$comp:$run" in
        "BUG line"*) v=compile ;;
        *AUDIT!*) v="ESCAPED (midopt unsound)" ;;
        *CAUGHT*|*threw*) v=runtime ;;
        *LEAK*) v=leak-check ;;
        *) if [ "$heap" != clean ] && [ "$heap" != - ] && [ "$heap" != nobuild ]; then v="heap-only"; else v=ESCAPED; fi ;;
    esac
    printf "%-28s %-26s %-30s %-10s %s\n" "$b" "$comp" "$run" "$heap" "$v"
done
echo "(details in $OUT)"
