#!/usr/bin/env bash
# End-to-end test of bin/cyborg: init, JIT run, incremental AOT build,
# header dependency tracking, profiles, single-file mode and error exits.
# Usage: sketch/cyborg/test-cyborg.sh   (from anywhere; needs bin/cyborg)
set -u
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
C="$ROOT/bin/cyborg"
W=$(mktemp -d "${TMPDIR:-/tmp}/cyborg-test.XXXXXX")
trap 'rm -rf "$W"' EXIT
fails=0
ok ()   { printf "  ok    %s\n" "$1"; }
bad ()  { printf "  FAIL  %s\n" "$1"; fails=$((fails + 1)); }
expect () { if eval "$2"; then ok "$1"; else bad "$1"; fi; }

cd "$W" && mkdir demo && cd demo
"$C" init demo > /dev/null
expect "init writes a manifest" '[ -f cyproj.toml ] && [ -f src/main.cy ] && grep -q .cyborg .gitignore'
printf '#ifndef U_H\n#define U_H\nint twice(int x);\n#endif\n' > src/util.h
printf '#include "util.h"\nint twice(int x) { return 2 * x; }\n' > src/util.cy
printf '#include <stdio.h>\n#include "util.h"\nint main(int c, char **v) { printf("%%d %%d\\n", twice(21), c - 1); return 0; }\n' > src/main.cy

expect "run (JIT) passes arguments" '[ "$("$C" run -- a "b c")" = "42 2" ]'
out=$("$C" build 2>&1)
expect "build compiles both units" 'echo "$out" | grep -q "compile   src/main.cy" && echo "$out" | grep -q "compile   src/util.cy"'
expect "built binary runs" '[ "$(.cyborg/build/debug/demo x)" = "42 1" ]'
expect "second build is up to date" '"$C" build 2>&1 | grep -q "up to date"'
sleep 0.02; touch src/util.cy
out=$("$C" build 2>&1)
expect "touching a source rebuilds only it" 'echo "$out" | grep -q "compile   src/util.cy" && ! echo "$out" | grep -q "src/main.cy"'
sleep 0.02; touch src/util.h
out=$("$C" build 2>&1)
expect "touching a header rebuilds its includers" 'echo "$out" | grep -q "compile   src/main.cy" && echo "$out" | grep -q "compile   src/util.cy"'
sed -i 's/^\[compiler\]/[compiler]\nopt = 1/' cyproj.toml
expect "changed flags rebuild" '"$C" build 2>&1 | grep -q "compile   src/main.cy"'
expect "release profile builds separately" '"$C" build --release > /dev/null && [ -x .cyborg/build/release/demo ]'
expect "run --aot" '[ "$("$C" run --aot p q)" = "42 2" ]'
expect "-o names the output" '"$C" build -o out.bin > /dev/null && [ "$(./out.bin)" = "42 0" ]'
expect "unknown profile fails" '! "$C" build --profile nope 2> /dev/null'
expect "clean removes the build" '"$C" clean > /dev/null && [ ! -d .cyborg/build ]'

cd "$W" && mkdir bad && cd bad
printf 'name = "bad\n' > cyproj.toml
expect "TOML error names file:line:col" '"$C" info 2>&1 | grep -q "cyproj.toml:1:12: unterminated string"'
printf 'name = "bad"\n' > cyproj.toml; printf 'int main() { return x; }\n' > main.cy
expect "compile error fails the build" '! "$C" build > /dev/null 2>&1'
expect "failed unit gets no .deps" '[ ! -f .cyborg/build/debug/main.deps ]'

cd "$W"
printf '#include <stdio.h>\nint main(int c, char **v) { printf("single %%d\\n", c); return 5; }\n' > tool.cy
"$C" run tool.cy a b > single.txt; rc=$?
expect "single-file run, exit status passes through" '[ "$(cat single.txt)" = "single 3" ] && [ $rc -eq 5 ]'
expect "no manifest is an error" 'mkdir empty && cd empty && ! "$C" build 2> /dev/null; cd "$W"'

# ---- libraries and [deps] ----
cd "$W" && mkdir -p ws/core/include ws/core/src ws/app/src ws/mid/src && cd ws
cat > core/include/shape.h <<'H'
#ifndef SHAPE_H
#define SHAPE_H
#include "list.h"
class Shape {
    String Name;
    int Sides;
    Shape(String n, int s) { Name = n; Sides = s; }
    virtual String Describe() { return f"{Name}/{Sides}"; }
};
List<String> shape_names(int n);
int shape_total(List<owned Shape*> *shapes);
#endif
H
cat > core/src/core.cy <<'H'
#include "shape.h"
List<String> shape_names(int n) {
    auto out = List<String>();
    for (int i = 0; i < n; i++) out.Add(f"s{i}");
    return out;
}
int shape_total(List<owned Shape*> *shapes) {
    int t = 0;
    for (Shape *s in shapes) t += s.Sides;
    return t;
}
H
cat > mid/src/mid.cy <<'H'
#include "shape.h"
int mid_total() {
    auto shapes = List<owned Shape*>();
    shapes.Add(new Shape("tri", 3));
    shapes.Add(new Shape("sq", 4));
    return shape_total(&shapes);
}
H
cat > app/src/main.cy <<'H'
#include <stdio.h>
#include "shape.h"
int mid_total();
int main() {
    auto names = shape_names(2);
    printf("%s %d\n", (const char *) names.Join(","), mid_total());
    return 0;
}
H
printf 'name = "core"\nkind = "lib"\nincludes = ["include"]\n[link]\nlibs = ["m"]\n' > core/cyproj.toml
printf 'name = "mid"\nkind = "lib"\n[deps]\ncore = { path = "../core" }\n' > mid/cyproj.toml
printf 'name = "app"\n[deps]\nmid = { path = "../mid" }\ncore = "../core"\n' > app/cyproj.toml
cd core
expect "lib builds a static archive" '"$C" build > /dev/null 2>&1 && [ -f .cyborg/build/debug/libcore.a ]'
expect "a lib can't be run" '! "$C" run > /dev/null 2>&1'
expect "info says lib, static" '"$C" info | grep -q "(lib, static)"'
cd ../app
expect "app links its deps (diamond)" '"$C" build > /dev/null 2>&1 && [ "$(.cyborg/build/debug/app)" = "s0,s1 7" ]'
expect "app runs its deps' sources in the JIT" '[ "$("$C" run)" = "s0,s1 7" ]'
expect "deps up to date" '"$C" build 2>&1 | grep -q "up to date .cyborg/build/debug/app"'
sleep 0.02; touch ../core/include/shape.h
out=$("$C" build 2>&1)
expect "lib header change rebuilds lib, its dependents and app" 'echo "$out" | grep -q "compile   src/core.cy" && echo "$out" | grep -q "compile   src/mid.cy" && echo "$out" | grep -q "compile   src/main.cy"'
expect "each dep built once" '[ "$(echo "$out" | grep -c "building core")" = 1 ]'
sed -i 's/kind = "lib"/kind = "lib"\nlib_type = "shared"/' ../core/cyproj.toml
expect "shared lib dependency" '"$C" build > /dev/null 2>&1 && [ -f ../core/.cyborg/build/debug/libcore.so ] && [ "$(.cyborg/build/debug/app)" = "s0,s1 7" ]'
expect "shared lib is loaded at run time" 'ldd .cyborg/build/debug/app | grep -q libcore.so'
cd ..
printf 'name = "a"\nkind = "lib"\n[deps]\nb = "../b"\n' > a.cyproj; mkdir -p cyc/a cyc/b; mv a.cyproj cyc/a/cyproj.toml
printf 'name = "b"\nkind = "lib"\n[deps]\na = "../a"\n' > cyc/b/cyproj.toml; touch cyc/a/main.cy cyc/b/main.cy
expect "dependency cycle is an error" '(cd cyc/a && "$C" info 2>&1 | grep -q "dependency cycle")'
mkdir -p notlib && printf 'name = "x"\n[deps]\napp = "../app"\n' > notlib/cyproj.toml && touch notlib/main.cy
expect "an exe can't be a dependency" '(cd notlib && "$C" info 2>&1 | grep -q "only a lib can be a dependency")'
expect "missing dependency path" '(cd notlib && printf "name = \"x\"\n[deps]\nq = \"../nope\"\n" > cyproj.toml && "$C" info 2>&1 | grep -q "no such directory")'

printf "cyborg: %s\n" "$([ $fails -eq 0 ] && echo "all passed" || echo "$fails failed")"
exit $fails
