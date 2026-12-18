/* 062: a for-in loop that may keep its element (`best = s;`) takes a
 * reference only for the elements it keeps.
 *
 * Every element used to get a reference of its own, and the same assignment
 * turned off the loop's per-iteration release, so each pass over a list
 * pinned all its Strings until the function returned. */
#include <stdio.h>
#include <string.h>
#include <list.h>

static int rc (String s) {
    unsigned *h;
    memcpy (&h, &s, sizeof h);
    return (int) h[-1];
}

int main () {
    int fails = 0;
    List<String> l;
    for (int i = 0; i < 5; i++) l.Add (f"s{i}");
    String e0 = l.Get (0);                      /* one reference of its own */
    String best = "";
    for (int pass = 0; pass < 3; pass++)
        for (String s in l) { if (s.Length () > 100) best = s; }
    if (rc (e0) != 2) { printf ("FAIL unkept element pinned: rc %d\n", rc (e0)); fails++; }

    for (String s in l) { if (s == "s3") best = s; }
    l.Clear ();                                 /* the list lets go of s3 */
    String junk = f"zz{9}";
    if (strcmp ((const char *) best, "s3") != 0) {
        printf ("FAIL kept element dangles: \"%s\"\n", (const char *) best); fails++;
    }
    if (fails == 0) printf ("ok %s\n", (const char *) junk);
    return fails;
}
