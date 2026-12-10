#!/bin/bash
# usage: sketch/any-free/preload.sh [allocator.so ...]
# Run every cy-validate test with a replacement malloc preloaded.  JIT code
# must call the same allocator as the runtime compiled into classyc; when it
# called glibc's malloc straight from a dlopen'd libc, tcmalloc aborted
# ("Attempt to free invalid pointer") and jemalloc crashed on any Any<I>
# delete (val-012/013/014/059-062).
cd "$(dirname "$0")/../.."
libs=("$@"); [ ${#libs[@]} = 0 ] && libs=(/usr/lib/libtcmalloc_minimal.so.4 /usr/lib/libjemalloc.so.2)
for lib in "${libs[@]}"; do
  [ -f "$lib" ] || { echo "skip $lib (not installed)"; continue; }
  bad=0
  for f in cy-validate/val-*.cy; do
    fl=$(sed -n '1s|.*REQUIRES: *\(.*\) \*/.*|\1|p' "$f")
    if ! LD_PRELOAD=$lib timeout 120 ./bin/classyc $fl -I include "$f" -eg > /dev/null 2>&1 < /dev/null; then
      echo "  FAIL $(basename "$f") under $(basename "$lib")"; bad=$((bad+1))
    fi
  done
  echo "$(basename "$lib"): $bad failing"
done
