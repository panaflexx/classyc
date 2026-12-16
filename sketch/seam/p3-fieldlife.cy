#include <stdio.h>
#include <string.h>
#include "list.h"
class Tag { String Name; Tag(String n) { Name = n; } };
String keep_from(Tag *t) { String s = t.Name; return s; }
int main() {
    Tag *t = new Tag(f"dyn{7}");
    String local = t.Name;
    unsigned *rc = (unsigned *)(char *) local;
    printf("refs before delete: %u\n", rc[-1]);
    delete t;
    String filler = f"overwrite{12345678}";
    printf("local after delete: '%s' (filler %s)\n", local, filler);

    List<String> *l = new List<String>();
    l.Add(f"elem{1}");
    String e0 = l[0];
    delete l;
    printf("list read after delete: '%s'\n", e0);
    return 0;
}
