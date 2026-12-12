/* String pitfalls that compile without a warning. */
#include <stdio.h>
#include <string.h>

int main() {
    /* 1. A literal + an int is C pointer arithmetic, not concatenation:
          "rows: " + 3 points 3 bytes into the literal.  Past its end it is
          undefined behaviour.  Make the left side a String. */
    printf("[%s] [%s]\n", "rows: " + 3, (String) "rows: " + 3);

    /* 2. find() returns (size_t) -1 when absent, and 0 for a match at the
          start: `if (s.find (x))` is backwards.  Use contains(). */
    String s = "hello";
    printf("if-find hello: %d, contains: %d\n", s.find("hello") ? 1 : 0, s.contains("hello"));

    /* 3. == compares text.  s == 0 is a null test, not a comparison with "".
          A String compared with a char * variable compares addresses. */
    String a = (String) "x" + 1, b = (String) "x" + 1;
    char *p = (char *) b;
    printf("== %d, equals %d, null %d, ptr %d\n", a == b, a.equals(b), a == 0, a == p);

    /* 4. upper() / lower() change ASCII letters only. */
    printf("%s\n", "grüße".upper());

    /* 5. A String can't be indexed directly; cast to char * (bytes, not code points). */
    printf("byte 1: %c\n", ((char *) s)[1]);
    return 0;
}
