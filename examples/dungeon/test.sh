#!/bin/sh
# Play the walkthrough through the JIT, a release and a debug build: each
# must win and free everything (CY_MEM_STATS=check).
#   ./test.sh            (from examples/dungeon; uses ../../bin/cyborg)
set -e
cd "$(dirname "$0")"
CYBORG=${CYBORG:-../../bin/cyborg}
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
fail=0

check() {  # check NAME FILE: a win, and nothing left alive at exit
    if grep -q 'Your score is 100 of 100' "$2" && grep -q 'Master of the Lantern Below' "$2" \
       && ! grep -q 'alive at exit' "$2"; then
        echo "ok   $1"
    else
        echo "FAIL $1"; tail -20 "$2"; fail=1
    fi
}

CY_MEM_STATS=check "$CYBORG" run -- --no-color < walkthrough.txt > "$tmp/jit.out" 2>&1 || true
check "jit walkthrough" "$tmp/jit.out"

"$CYBORG" build --release > "$tmp/build.out" 2>&1 || { echo "FAIL build"; cat "$tmp/build.out"; exit 1; }
CY_MEM_STATS=check ./.cyborg/build/release/dungeon --no-color < walkthrough.txt > "$tmp/aot.out" 2>&1 || true
check "native walkthrough" "$tmp/aot.out"

"$CYBORG" build > "$tmp/build.out" 2>&1 || { echo "FAIL debug build"; cat "$tmp/build.out"; exit 1; }
CY_MEM_STATS=check ./.cyborg/build/debug/dungeon --no-color < walkthrough.txt > "$tmp/dbg.out" 2>&1 || true
check "debug walkthrough" "$tmp/dbg.out"

# save, start over, restore: the score comes back
head -12 walkthrough.txt > "$tmp/a.txt"; echo save >> "$tmp/a.txt"
./.cyborg/build/release/dungeon --save "$tmp/g.sav" < "$tmp/a.txt" > /dev/null
printf 'restore\nscore\n' | ./.cyborg/build/release/dungeon --save "$tmp/g.sav" > "$tmp/r.out"
if grep -q 'Your score is 5 of 100' "$tmp/r.out"; then echo "ok   save/restore"; else echo "FAIL save/restore"; cat "$tmp/r.out"; fail=1; fi

# the parser's manners: typos, polite lead-ins, USE, a nickname, quips
printf 'call me cat\nnorht\ntake burd\nI want to eat the bird\ncould I grab that loose bar?\nn\ne\nuse bar on slab\nwhat now\nquit\n' \
    | CY_MEM_STATS=check ./.cyborg/build/release/dungeon --no-color > "$tmp/talk.out" 2>&1 || true
ok=1
for want in "Very well, Cat" '(taking "norht" as "north")' '(taking "burd" as "bird")' \
            "The gull has had exactly the same idea" "Taken." "Your score went up by 5" "The journal: Try HINT"; do
    grep -qF "$want" "$tmp/talk.out" || { echo "  missing: $want"; ok=0; }
done
grep -q 'alive at exit' "$tmp/talk.out" && { echo "  leaked"; ok=0; }
if [ $ok = 1 ]; then echo "ok   parser manners"; else echo "FAIL parser manners"; cat "$tmp/talk.out"; fail=1; fi

# the model path, against test/fake-llm.cy (a stand-in for llama-server)
CLASSYC=${CLASSYC:-$(dirname "$CYBORG")/classyc}
"$CLASSYC" -I ../../include test/fake-llm.cy -eg > "$tmp/fake.port" 2> "$tmp/fake.err" &
fake=$!
trap 'kill $fake 2>/dev/null || true; rm -rf "$tmp"' EXIT
for i in $(seq 100); do [ -s "$tmp/fake.port" ] && break; sleep 0.1; done
port=$(head -1 "$tmp/fake.port")
printf 'hello\nn\ntake bar\nn\ne\ncould I maybe lever that big stone up with the iron thing?\nwho built this place?\nask journal about the tide\nyou useless pile of paper\n' \
    | CY_MEM_STATS=check ./.cyborg/build/release/dungeon --no-color --llm "http://127.0.0.1:$port" > "$tmp/llm.out" 2>&1
llm_ok=1
for want in "Hello yourself" "(pry slab with bar)" "Your score went up by 5" \
            "FAKE: heard who built this place? [remembers the slab]" "FAKE: heard about the tide" \
            "FAKE: heard you useless pile of paper [comeback]"; do
    grep -q -F "$want" "$tmp/llm.out" || { echo "  missing: $want"; llm_ok=0; }
done
grep -q 'alive at exit' "$tmp/llm.out" && { echo "  leaked"; llm_ok=0; }
if [ $llm_ok = 1 ]; then echo "ok   chat with a model"; else echo "FAIL chat with a model"; cat "$tmp/llm.out" | tail -20; fail=1; fi
kill $fake 2>/dev/null || true

# no server: the journal goes quiet once, and the game plays on
printf 'who built this place?\nhello\n' \
    | ./.cyborg/build/release/dungeon --no-color --llm http://127.0.0.1:9 > "$tmp/down.out" 2>&1
if grep -q 'gone quiet' "$tmp/down.out" && grep -q 'Hello yourself' "$tmp/down.out"; then
    echo "ok   model unreachable"
else
    echo "FAIL model unreachable"; cat "$tmp/down.out" | tail -10; fail=1
fi

# a broken world is reported, not crashed on
printf 'title = "x"\nstart = "nowhere"\n[rooms.a]\nname = "A"\ndesc = "A."\npos = [0, 0, 0]\n' > "$tmp/bad.toml"
if ./.cyborg/build/release/dungeon --world "$tmp/bad.toml" < /dev/null 2>&1 | grep -q "start room nowhere doesn't exist"; then
    echo "ok   bad world"
else
    echo "FAIL bad world"; fail=1
fi

exit $fail
