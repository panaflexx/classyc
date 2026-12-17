/* bugs/053: a quote inside an f-string's {expr} ended the f-string.
 * f"{l.Join(",")} done" lexed as f"{l.Join(" , ")} done": the lexer
 * stopped at the first ", so the parser saw a declarator list and
 * reported "syntax error on identifier 's'" far from the cause.  Inside
 * {...} a string or character literal now belongs to the expression,
 * braces and colons included; {{ and }} stay literal braces outside. */
#include <stdio.h>
#include <string.h>
#include "list.h"

int fails = 0;
void expect(const char *what, String got, const char *want) {
    if (strcmp(got, want) != 0) {
        printf("FAIL %s: got [%s], want [%s]\n", what, (const char *) got, want);
        fails++;
    }
}

int main() {
    auto l = List<String>();
    l.Add("a");
    l.Add("b");
    int n = 3;
    expect("call with a string argument", f"{l.Join(",")} done", "a,b done");
    expect("string literal", f"<{"x"}>", "<x>");
    expect("braces inside a nested string", f"{"}"}{"{"}", "}{");
    expect("literal braces", f"{{{n}}}", "{3}");
    expect("colon inside a nested string", f"{"a:b"}", "a:b");
    expect("?: with string arms", f"{n > 2 ? "big:yes" : "small"}", "big:yes");
    expect("format spec after a nested string", f"[{"x".Upper():3s}]", "[  X]");
    expect("f-string inside an f-string", f"{f"in{"ner"}"}", "inner");
    expect("old escaped form still works", f"{l.Join(\"+\")}", "a+b");
    expect("character literal", f"{'q'}", "q");
    if (fails == 0) printf("ok\n");
    return fails;
}
