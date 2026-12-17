/* bugs/052: `for (String s in list) outer = s;` kept a dangling String.
 * The open-coded for-in over a List<String> (and a Map's String keys and
 * values) bound each element straight from the collection's buffer, without
 * the reference Get takes.  When the body copied it into a String declared
 * outside the loop, or returned it, freeing the collection freed the String
 * too, and `outer` read freed memory.  Found by cyborg's versioned library
 * search (platform.h), which kept the best of a block-local Path.Glob list.
 * The loop now takes a reference when the body can keep the element. */
#include <stdio.h>
#include <string.h>
#include "list.h"
#include "map.h"

List<String> make(String tag) {
    auto out = List<String>();
    out.Add(f"{tag}-1");
    out.Add(f"{tag}-2");
    return out;
}

String last_of(String tag) {
    auto l = make(tag);
    for (String s in l)
        if (s.EndsWith("-2")) return s;
    return "";
}

int fails = 0;
void expect(const char *what, String got, const char *want) {
    if (strcmp(got, want) != 0) {
        printf("FAIL %s: got [%s], want [%s]\n", what, (const char *) got, want);
        fails++;
    }
}

int main() {
    String a = "";
    {
        auto l = make("a");
        for (String s in l) a = s;
    }
    String noise = make("x").Join(",") + " overwrites freed memory";
    expect("block-local list", a, "a-2");

    String b = "";
    for (int i = 0; i < 3; i++) {
        auto l = make(f"b{i}");
        for (String s in l)
            if (b.Empty() || s > b) b = s;
    }
    expect("list per iteration", b, "b2-2");

    expect("returned element", last_of("r"), "r-2");

    String k = "";
    String v = "";
    {
        auto m = Map<String, String>();
        m.Set(f"key{1}", f"val{1}");
        for (auto key, val in m) {
            k = key;
            v = val;
        }
    }
    String noise2 = make("y").Join(",") + " again";
    expect("map key", k, "key1");
    expect("map value", v, "val1");

    if (fails == 0) printf("ok\n");
    return fails;
}
