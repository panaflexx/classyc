#!/bin/sh
# memsweep.sh [classyc] — run every example / validation / bug / snippet
# program with CY_MEM_STATS=1 and list those that leave anything alive at exit.
C="${1:-./bin/classyc}"
for f in examples/*.cy cy-validate/val-*.cy bugs/*.cy newdocs/snippets/*.cy; do
  grep -qE '@expect:[[:space:]]*skip' "$f" && continue
  case "$(basename $f .cy)" in webmain|webmake) continue;; esac
  extra=$(sed -n '1,5p' "$f" | sed -n 's|.*REQUIRES:\([^*]*\)\*/.*|\1|p')
  flags=$(grep -m1 -oE '@flags:.*' "$f" | sed 's/@flags://; s/\*\/.*//')
  sflags=$(grep -m1 -oE '^// FLAGS:.*' "$f" | sed 's|// FLAGS:||')
  r=$(cd "$(dirname $f)" && CY_MEM_STATS=1 DOCSEARCH_BATCH=1 DOCSEARCH_MAX=80 timeout 60 "$OLDPWD/$C" -I "$OLDPWD/include" $flags $sflags $extra "$(basename $f)" -eg < /dev/null 2>&1 >/dev/null | grep '^mem:' | tail -1)
  case "$r" in
    "mem: 0 strings, 0 dict nodes, 0 objects alive at exit"|"") ;;
    *) echo "$f: $r";;
  esac
done
