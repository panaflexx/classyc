#include <stdio.h>
#include "list.h"
void Give(String *out, int i) { String s = f"v{i}"; *out = s; }
bool Give2(String *out, int i) { *out = f"w{i}"; return true; }
int main() {
    int bad = 0;
    for (int i = 0; i < 1000; i++) {
        String w; Give(&w, i);
        String x; Give2(&x, i);
        List<String> junk = List<String>(); junk.Add(f"junk{i}junkjunk");
        if (w != f"v{i}" || x != f"w{i}") bad++;
    }
    String keep; Give(&keep, 7);
    for (int i = 0; i < 100; i++) { String t = f"zzzz{i}"; }
    printf("bad %d keep %s\n", bad, keep);
    return 0;
}
