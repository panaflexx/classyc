/* A String assigned to an outer local inside nested loops, from a list
   that dies at the end of the inner block (platform.h versioned search). */
#include <stdio.h>
#include "list.h"
#include "file.h"

int main() {
    String best = "";
    auto dirs = List<String>();
    dirs.Add("/usr/lib");
    auto pats = List<String>();
    pats.Add("libz.so.*");
    for (String d in dirs) {
        for (String pat in pats) {
            auto hits = Path.Glob(d, pat);
            for (String h in hits)
                if (best.Empty() || h > best) best = h;
        }
        if (!best.Empty()) {
            String p = Path.Join(d, best);
            printf("found %s\n", (const char *) p);
        }
    }
    String b2 = "";
    for (int i = 0; i < 3; i++) {
        auto hits = List<String>();
        hits.Add(f"x{i}.so.{i}");
        for (String h in hits) b2 = h;
    }
    printf("b2 %s\n", (const char *) b2);
    return 0;
}
