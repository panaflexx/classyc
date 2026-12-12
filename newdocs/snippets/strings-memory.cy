/* String lifetimes: refcounting, the per-scope arena, detach and attach. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "list.h"

extern void c2m_str_drop(const char *s);

class Door { String State; };

/* a returned String passes to the caller */
String label(int i) { return f"item-{i}"; }

int main() {
    /* a read gives this scope its own reference: overwriting or deleting the
       owner doesn't affect it */
    Door *d = new Door();
    d.State = f"closed{1}";
    String was = d.State;
    d.State = "open";
    delete d;
    printf("was %s\n", was);

    List<String> *xs = new List<String>();
    xs.Add(label(7));
    String first = xs[0];
    delete xs;
    printf("first %s\n", first);

    /* a char * becomes a String by a copy, so the String doesn't alias it */
    char buf[16];
    strcpy(buf, "buffer");
    String copy = buf;
    buf[0] = 'B';
    printf("%s / %s\n", copy, buf);

    /* detach: the String leaves the scope's arena; release it with c2m_str_drop */
    String kept = label(42).detach();
    printf("detached %s\n", kept);
    c2m_str_drop(kept);

    /* attach: adopt a malloc'd buffer (it is realloc'd to add the header,
       so the old pointer must not be used again) */
    char *raw = strdup("from C");
    String adopted = String.attach(raw);
    printf("attached %s\n", adopted);

    /* handing a String to C code that will free() it: give it a strdup */
    char *for_c = strdup((char *) adopted);
    free(for_c);
    return 0;
}
