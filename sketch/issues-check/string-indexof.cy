/* EXPECT run
 * IndexOf is the code-point index or -1. Contains is IndexOf >= 0.
 * LastIndexOf("") is Length(). A null String is empty text.
 */
#include <stdio.h>
int main() {
    String s = "Schöne Grüße";
    int i = s.IndexOf("ü");
    int last = s.LastIndexOf("ü");
    int miss = s.IndexOf("zzz");
    int empty = s.IndexOf("");
    String none = 0;
    printf("index=%d last=%d miss=%d empty=%d contains=%d\n",
           i, last, miss, empty, s.Contains("Grü"));
    printf("null-miss=%d null-empty=%d null-last=%d\n",
           none.IndexOf("x"), none.IndexOf(""), none.LastIndexOf(""));
    if (i != 9 || last != 9 || miss != -1 || empty != 0) return 1;
    if (s.Contains("Grü") != 1 || s.Contains("zzz") != 0) return 1;
    if (s.LastIndexOf("") != (int) s.Length()) return 1;
    if (none.IndexOf("x") != -1 || none.IndexOf("") != 0) return 1;
    if (none.LastIndexOf("") != 0 || none.Contains("") != 1) return 1;
    /* 0 is a hit and is false in a C condition. -1 is a miss and is true. */
    if ((s.IndexOf("S") ? 1 : 0) != 0) return 1;
    if ((miss ? 1 : 0) != 1) return 1;
    return 0;
}
