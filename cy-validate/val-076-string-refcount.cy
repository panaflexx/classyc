/* val-076-string-refcount.cy — Strings are reference counted.
 *
 *   every String has a header {magic, count} before its bytes
 *   a literal              static data with an immortal count: no copy
 *   a char * -> String     a copy (`String s = buf;`, a char * argument)
 *   a field / global /     one more reference to the same bytes (Strings are
 *   collection slot        immutable, so sharing is a copy as far as anyone
 *                          can tell); the old value's reference is released
 *   a collection read      the reader's scope gets its own reference, so the
 *                          String outlives a Remove / overwrite / delete
 *   detach                 the same String, no longer released by a scope
 *   threads                counts are atomic: readers on several threads
 *                          share Strings safely
 *
 * Run: ./bin/classyc -I include cy-validate/val-076-string-refcount.cy -eg
 * @expect: exit 0
 */
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include <malloc.h>
#include <pthread.h>
#include "list.h"
#include "map.h"

extern void c2m_str_drop (const char *s);

int passed = 0, failed = 0;
void check(int cond, const char *label) {
    if (cond) { printf("  PASS  %s\n", label); passed++; }
    else      { printf("  FAIL  %s\n", label); failed++; }
}
long heap() { struct mallinfo2 m = mallinfo2(); return (long) m.uordblks; }

/* the word before a String's bytes is its count (include/cstring.h) */
#define REFS(s) ((unsigned int *) (char *) (s))[-1]

class Tag { String Name; };
String gname;

String take_char(String s) { return s; }

List<String> *shared;
static void *reader(void *arg) {
    long n = 0;
    for (int r = 0; r < 2000; r++)
        for (int i = 0; i < shared->Count(); i++) {
            String s = shared->Get(i);
            n += s.length();
        }
    return (void *) n;
}

int main() {
    printf("=== val-076 String reference counts ===\n\n");

    printf("-- literals and char * --\n");
    String lit = "hello";
    check(REFS(lit) == 0xffffffffu, "a literal String is static, never counted");
    char buf[16];
    strcpy(buf, "abc");
    String fromBuf = buf;
    buf[0] = 'X';
    check(strcmp(fromBuf, "abc") == 0, "a char array becomes a String by a copy");
    char *heapBuf = strdup("xyz");
    String arg = take_char(heapBuf);
    free(heapBuf);
    check(strcmp(arg, "xyz") == 0, "a char * argument for a String parameter is copied");

    printf("\n-- sharing --\n");
    String made = (String)"n" + 42;
    unsigned int before = REFS(made);
    Tag t;
    t.Name = made;
    check((char *) t.Name == (char *) made && REFS(made) == before + 1,
          "a field shares the String, adding a reference");
    t.Name = "other";
    check(REFS(made) == before, "reassigning the field releases it");
    gname = made;
    check(REFS(made) == before + 1, "a global holds a reference");
    gname = "g";
    check(REFS(made) == before, "and releases it when reassigned");

    printf("\n-- collection reads outlive the collection --\n");
    List<String> *xs = new List<String>();
    xs->Add((String)"item-" + 1);
    String first = xs->Get(0);
    xs->RemoveAt(0);
    check(strcmp(first, "item-1") == 0, "a List read outlives RemoveAt");
    xs->Add((String)"item-" + 2);
    String last = xs->Last();
    delete xs;
    check(strcmp(last, "item-2") == 0, "a List read outlives delete");
    Map<int, String> *m = new Map<int, String>();
    m->Set(1, (String)"v" + 1);
    String v = m->Get(1);
    m->Set(1, (String)"v" + 2);
    check(strcmp(v, "v1") == 0 && strcmp(m->Get(1), "v2") == 0, "a Map read outlives an overwrite");
    delete m;

    printf("\n-- detach --\n");
    String esc;
    {
        String inner = (String)"esc-" + 7;
        esc = inner.detach();
    }
    check(strcmp(esc, "esc-7") == 0 && REFS(esc) == 1, "a detached String outlives its scope");
    c2m_str_drop(esc);

    printf("\n-- threads --\n");
    shared = new List<String>();
    for (int i = 0; i < 64; i++) shared->Add((String)"shared-" + i);
    pthread_t th[4];
    for (int i = 0; i < 4; i++) pthread_create(&th[i], NULL, reader, NULL);
    long total = 0;
    for (int i = 0; i < 4; i++) { void *r = NULL; pthread_join(th[i], &r); total += (long) r; }
    int ok = 1;
    for (int i = 0; i < shared->Count(); i++) if (REFS(shared->Get(i)) != 2) ok = 0;
    check(total > 0 && ok, "four threads read shared Strings; counts end where they began");
    delete shared;

    printf("\n-- no leaks --\n");
    long h0 = heap();
    for (int i = 0; i < 20000; i++) {
        List<String> *l = new List<String>();
        l->Add((String)"k" + i);
        String s = l->Get(0);
        Tag tg;
        tg.Name = s;
        gname = tg.Name;
        char tmp[8];
        strcpy(tmp, "c");
        String c = tmp;
        delete l;
    }
    gname = "done";
    check(heap() - h0 < 4096, "heap doesn't grow over 20000 rounds");

    printf("\n=== %d passed, %d failed ===\n", passed, failed);
    return failed;
}
