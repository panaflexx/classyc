#!/bin/sh
# cy-bench/run-bench.sh — run the benchmark suite.
# Usage: sh cy-bench/run-bench.sh [path-to-classyc] [core|oop|chan|all]
#
#   core  Phase H: List pipeline, Map probes, vec<T, N> & Mat4f
#   oop   OOP features: dispatch (with and without -fno-devirt), properties,
#         Func and closures, Events, String ownership, exceptions
#   chan  Channels, value ownership, fibers (1w/2w), and pthreads
#   all   all of the above (default)
#
# Prints per-phase timings.  For A/B comparisons of header/compiler changes,
# interleave runs (see GEN-OPT-FINDINGS.md "Phase H") — absolute numbers are
# load-sensitive; ratios from interleaved runs are not.  The String and
# exception rows mostly time the runtime linked into classyc itself, so build
# classyc optimized (CMAKE_BUILD_TYPE=RelWithDebInfo or Release) first.

CLASSYC=${1:-./bin/classyc}
WHICH=${2:-all}
set -e

run() {
    echo "########## $*"
    "$CLASSYC" -I include -O2 "$@" -eg
}

if [ "$WHICH" = core ] || [ "$WHICH" = all ]; then
    for b in cy-bench/bench-list-pipeline.cy cy-bench/bench-map-probes.cy; do
        echo "########## $b"
        "$CLASSYC" -I include "$b" -eg
    done
    run cy-bench/bench-vec.cy
fi

if [ "$WHICH" = oop ] || [ "$WHICH" = all ]; then
    run cy-bench/bench-oop-dispatch.cy
    run -fno-devirt cy-bench/bench-oop-dispatch.cy
    run cy-bench/bench-oop-properties.cy
    run cy-bench/bench-oop-funcs.cy
    run cy-bench/bench-oop-events.cy
    run cy-bench/bench-oop-strings.cy
    run cy-bench/bench-oop-exceptions.cy
fi

if [ "$WHICH" = chan ] || [ "$WHICH" = all ]; then
    run -ffibers cy-bench/bench-chan.cy
fi
