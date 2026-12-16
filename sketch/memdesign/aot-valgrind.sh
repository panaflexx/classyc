#!/bin/sh
# aot-valgrind.sh — build programs AOT and run each with CY_MEM_STATS=check
# under a heap checker: catches double / invalid frees and use-after-free that
# a clean live count at exit can't.
#
# valgrind needs glibc's ld.so debug symbols on aarch64 (not installed here),
# so the default is libasan preloaded into the uninstrumented binary: it
# replaces malloc/free (double free, invalid free, libc calls on freed memory)
# and fills freed blocks with 0xbe, held in quarantine, so a use-after-free in
# compiled code reads garbage and fails its check.  CHECKER=valgrind selects
# valgrind.  Usage: sh sketch/memdesign/aot-valgrind.sh file.cy...
CHECKER="${CHECKER:-asan}"
ASAN_LIB="$(gcc -print-file-name=libasan.so)"
OUT="${TMPDIR:-/tmp}/aot-vg.$$"
mkdir -p "$OUT"
ok=0; bad=0
for f in "$@"; do
    b=$(basename "$f" .cy)
    flags=$(head -5 "$f" | sed -n -e 's/.*CY-FLAGS: *\([^*]*\).*/\1/p' -e 's|.*REQUIRES:\([^*]*\)\*/.*|\1|p')
    flags="$flags $(grep -m1 '@flags:' "$f" | sed 's/.*@flags: *//; s|\*/.*||')"
    mem=check; grep -q 'MEM-ALIVE:' "$f" && mem=
    if ! ./classyc-aot.sh -I include $flags "$f" -o "$OUT/$b" > "$OUT/$b.build" 2>&1; then
        printf "  BUILD  %s\n" "$f"; sed 's/^/         /' "$OUT/$b.build" | grep -i 'error' | head -3
        bad=$((bad + 1)); continue
    fi
    if [ "$CHECKER" = valgrind ]; then
        CY_MEM_STATS=$mem valgrind -q --error-exitcode=99 --leak-check=no \
            "$OUT/$b" > "$OUT/$b.out" 2> "$OUT/$b.vg"
    else
        CY_MEM_STATS=$mem LD_PRELOAD="$ASAN_LIB" \
            ASAN_OPTIONS=detect_leaks=0:verify_asan_link_order=0:max_free_fill_size=65536:free_fill_byte=190:quarantine_size_mb=256:exitcode=99 \
            "$OUT/$b" > "$OUT/$b.out" 2> "$OUT/$b.vg"
    fi
    rc=$?
    if [ $rc -eq 99 ] || grep -q '==[0-9]*==' "$OUT/$b.vg"; then
        printf "  VG     %s\n" "$f"; grep '==[0-9]*==' "$OUT/$b.vg" | head -8 | sed 's/^/         /'
        bad=$((bad + 1))
    elif [ $rc -eq 70 ]; then
        printf "  LEAK   %s\n" "$f"; grep '^mem:' "$OUT/$b.vg" | sed 's/^/         /'
        bad=$((bad + 1))
    elif [ $rc -ne 0 ]; then
        printf "  FAIL   %s (exit %d)\n" "$f" $rc
        grep -h 'FAIL' "$OUT/$b.out" | head -5 | sed 's/^/         /'
        head -3 "$OUT/$b.vg" | sed 's/^/         /'
        bad=$((bad + 1))
    else
        printf "  ok     %s\n" "$f"; ok=$((ok + 1))
    fi
done
printf "aot+valgrind: %d clean, %d problems  (outputs in %s)\n" $ok $bad "$OUT"
