#!/bin/sh
# Run the outstanding-issue probes. From the repo root:
#   sh sketch/issues-check/run.sh
set -u
CLASSYC="${CLASSYC:-./bin/classyc}"
DIR="$(dirname "$0")"
cd "$(dirname "$0")/../.." || exit 1

for f in "$DIR"/*.cy; do
    name=$(basename "$f")
    expect=$(sed -n 's/^\/\* EXPECT \([a-z-]*\).*/\1/p' "$f" | head -n 1)
    [ -n "$expect" ] || expect=run
    out=$(mktemp)
    "$CLASSYC" -g -I include "$f" -eg >"$out" 2>&1
    rc=$?
    printf '=== %s expect=%s rc=%s ===\n' "$name" "$expect" "$rc"
    cat "$out"
    rm -f "$out"
    printf '\n'
done
