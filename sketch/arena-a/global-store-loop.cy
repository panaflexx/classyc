#include <stdio.h>
#include <string.h>
#include <malloc.h>
#include "list.h"
long heap() { struct mallinfo2 m = mallinfo2(); return (long) m.uordblks; }
class Tag { String Name; };
String gname;
int main() {
    long h0 = heap();
    for (int i = 0; i < 20000; i++) {
#if VARIANT == 1
        List<String> *l = new List<String>(); l->Add((String)"k" + i); String s = l->Get(0); delete l;
#elif VARIANT == 2
        String s = (String)"k" + i; Tag tg; tg.Name = s;
#elif VARIANT == 3
        String s = (String)"k" + i; gname = s;
#elif VARIANT == 4
        Tag tg; tg.Name = (String)"k" + i; gname = tg.Name;
#elif VARIANT == 5
        char tmp[8]; strcpy(tmp, "c"); String c = tmp;
#endif
    }
    gname = "done";
    printf("variant %d: %ld bytes\n", VARIANT, heap() - h0);
    return 0;
}
