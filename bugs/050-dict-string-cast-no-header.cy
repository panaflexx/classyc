/* bugs/050-dict-string-cast-no-header.cy
 *
 * Casting a dict string leaf to String (`(String)raw_id`) in N_CAST called
 * gen_dict_unwrap() instead of gen_dict_unwrap_for(), returning the raw
 * malloc'd DictValue.string_value without a c2m__str_hdr_t header.  Storing
 * that unheaded String in a Map<String, V>, List<String>, or class field ran
 * atomic refcount increment on (ptr - 4), corrupting glibc's malloc chunk
 * header so dict_destroy(d) aborted with `double free or corruption (out)`.
 * In addition, gen_dict_unwrap_for() unwrapped String targets without type
 * checking (segfaulting in strlen on numeric dict leaves), local memory-homed
 * initializers skipped maybe_unwrap_dict_value(), and subtree_allocates_string_p()
 * missed dict->String conversions so loops/functions converting dict leaves
 * leaked their String copies.
 *
 * Expected output: every line PASS, exit 0.   Found 2026-12-14.
 * Fixed 2026-12-14 (src/gen.c: route N_CAST TM_DICT through gen_dict_unwrap_for,
 * type-check String unwraps via gen_dict_unwrap_ptr before c2m_str_from, unwrap
 * memory-homed local initializers, and track dict->String in
 * subtree_allocates_string_p).
 */
#include <stdio.h>
#include <malloc.h>
#include "dict_types.h"
#include "map.h"
#include "list.h"

int passed = 0, failed = 0;
void check(int ok, const char *what) {
    printf("  %s  %s\n", ok ? "PASS" : "FAIL", what);
    if (ok) passed++; else failed++;
}
long heap_bytes(void) { struct mallinfo2 m = mallinfo2(); return (long) m.uordblks; }

class Holder {
    String id;
    Holder() {}
};

size_t read_dict_str_len(dict d) {
    String s = (String)d.name;
    return s.Length();
}

size_t read_dict_str_implicit_len(dict d) {
    String s = d.name;
    return s.Length();
}

int main(void) {
    /* 1. Explicit (String) cast in ternary stored in Map, List, and class field,
          then source dict destroyed. */
    auto m = Map<String, int>();
    auto xs = List<String>();
    Holder h;
    {
        dict w = json("{\"collection\":\"users\",\"doc\":{\"name\":\"Ada\",\"age\":36,\"_id\":\"doc-1\",\"nil\":null}}");
        dict doc = w.doc;
        dict raw_id = doc._id;
        String id = (raw_id != 0 && raw_id.Type() == DICT_STRING) ? (String)raw_id : NULL;
        String name = (String)doc.name;
        m[id] = 42;
        xs.Add(id);
        xs.Add(name);
        h.id = id;

        /* Address-taken local & local array initializer from dict leaf */
        String addr_s = doc.name;
        String *sp = &addr_s;
        String arr[1] = { doc._id };
        check(*sp == "Ada" && arr[0] == "doc-1", "memory-homed local String init from dict");

        /* NULL / missing dict leaf -> null String */
        String nul1 = (String)doc.nil;
        String nul2 = (String)doc.absent;
        check(nul1 == NULL && nul2 == NULL, "(String) of JSON null or missing key is NULL");

        dict_destroy(w);
    }
    check(m.ContainsKey("doc-1") && m["doc-1"] == 42, "Map<String, int> survives dict_destroy after (String) cast");
    check(xs.Count() == 2 && xs[0] == "doc-1" && xs[1] == "Ada", "List<String> survives dict_destroy after (String) cast");
    check(h.id == "doc-1", "class String field survives dict_destroy after (String) cast");

    /* 2. Non-string dict leaf throws TypeException on (String) cast and implicit String init. */
    {
        dict d = json("{\"age\":36}");
        int caught_cast = 0;
        try {
            String bad = (String)d.age;
            (void)bad;
        } catch (TypeException e) {
            caught_cast = 1;
        }
        check(caught_cast == 1, "(String) on numeric dict leaf throws TypeException");

        int caught_impl = 0;
        try {
            String bad2 = d.age;
            (void)bad2;
        } catch (TypeException e) {
            caught_impl = 1;
        }
        check(caught_impl == 1, "implicit String init on numeric dict leaf throws TypeException");
        dict_destroy(d);
    }

    /* 3. Tight loop converting dict leaves to String must reclaim tracked copies. */
    {
        dict d = json("{\"name\":\"0123456789abcdef0123456789abcdef\"}");
        for (int round = 0; round < 2; round++) {
            long h0 = heap_bytes();
            for (int i = 0; i < 5000; i++) {
                if (read_dict_str_len(d) != 32) failed++;
                if (read_dict_str_implicit_len(d) != 32) failed++;
            }
            if (round == 1) {
                long grew = heap_bytes() - h0;
                check(grew < 16384, "dict->String cast/init reclaims in loop (no leak)");
                if (grew >= 16384) printf("    (grew %ld bytes)\n", grew);
            }
        }
        dict_destroy(d);
    }

    printf("\n%d passed, %d failed\n", passed, failed);
    return failed;
}
