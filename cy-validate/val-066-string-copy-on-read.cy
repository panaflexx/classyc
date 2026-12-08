/* val-066-string-copy-on-read.cy — Strings read from fields and globals.
 *
 * A class field owns its String: assigning the field frees the old buffer.
 * So a local initialized or assigned from a field (or from a global), and a
 * String returned from a field, get their own copy (`s.clone ()`, a tracked
 * copy in the current scope).  A String global keeps a private copy of what
 * is stored into it, so it outlives the function that built the value.
 * (These were SHORTCOMINGS gotchas 10 and 11.)
 *
 * Run: ./bin/classyc -g -I include cy-validate/val-066-string-copy-on-read.cy -eg
 */
#include <stdio.h>
#include <string.h>

int passed = 0, failed = 0;
void check(int cond, const char *label) {
    if (cond) { printf("  PASS  %s\n", label); passed++; }
    else      { printf("  FAIL  %s\n", label); failed++; }
}

unsigned long c2m_str_checkpoint(void);

class Door {
    String State;
    String History;
    String Current() { return State; }
    void Go(String to) {
        String from = State;          /* a copy */
        State = to;                   /* frees the old buffer */
        History = History + from + ">" + to + " ";
    }
};

String last_loaded = "none";
static String cache;
void on_load(String what) { last_loaded = "loaded " + what; }
void remember(String s) { cache = s + "!"; }

int main() {
    printf("=== val-066: String copy on read ===\n");
    Door *d = new Door();
    d.State = "closed";
    d.History = "";

    String a = d.State;
    String b;
    b = d.State;
    String c = d.Current();
    d.State = "open";
    check(strcmp(a, "closed") == 0, "String s = obj.Field copies");
    check(strcmp(b, "closed") == 0, "s = obj.Field copies");
    check(strcmp(c, "closed") == 0, "a method returning a field returns a copy");

    d.Go("locked");
    d.Go("open");
    check(strcmp(d.History, "open>locked locked>open ") == 0, "inside a method: String from = State");

    on_load("a.txt");
    on_load("b.txt");
    check(strcmp(last_loaded, "loaded b.txt") == 0, "a global keeps a String built in a finished function");
    String l = last_loaded;
    on_load("c.txt");
    check(strcmp(l, "loaded b.txt") == 0 && strcmp(last_loaded, "loaded c.txt") == 0,
          "a local read from a global keeps its value");
    remember("x");
    check(strcmp(cache, "x!") == 0, "a static String too");

    String empty = d.History;
    d.History = 0;
    check(empty != 0 && d.History == 0, "a NULL field stays NULL");

    unsigned long mark = c2m_str_checkpoint();
    for (int i = 0; i < 10000; i++) {
        String s = d.State;
        if (s.length() != 4) failed++;
    }
    check(c2m_str_checkpoint() == mark, "copies made in a loop are released per iteration");
    for (int i = 0; i < 100000; i++) on_load("loop");
    check(strcmp(last_loaded, "loaded loop") == 0, "reassigning a global many times");

    delete d;
    printf("\n=== %d passed, %d failed ===\n", passed, failed);
    return failed;
}
