#include <stdio.h>
#include "list.h"
#include "file.h"

List<String> make(String d) {
    auto out = List<String>();
    out.Add(f"{d}-a.so.1");
    out.Add(f"{d}-a.so.2");
    return out;
}

int main() {
    /* A: glob directly */
    String a = "";
    {
        auto hits = Path.Glob("/usr/lib", "libz.so.*");
        for (String h in hits) a = h;
    }
    printf("A %s\n", (const char *) a);
    /* B: inside a for-in over a String list */
    String b = "";
    auto dirs = List<String>();
    dirs.Add("/usr/lib");
    for (String d in dirs) {
        auto hits = Path.Glob(d, "libz.so.*");
        for (String h in hits) b = h;
    }
    printf("B %s\n", (const char *) b);
    /* C: own function instead of Glob */
    String c = "";
    for (String d in dirs) {
        auto hits = make(d);
        for (String h in hits) c = h;
    }
    printf("C %s\n", (const char *) c);
    /* D: counted loop */
    String e = "";
    for (int i = 0; i < 1; i++) {
        auto hits = make("x");
        for (String h in hits) e = h;
    }
    printf("D %s\n", (const char *) e);
    return 0;
}
