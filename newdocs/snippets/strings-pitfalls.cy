/* String pitfalls. The literal-plus-number line and the String/char * compare warn. */
#include <stdio.h>
#include <string.h>

int main() {
    /* 1. A literal + an int is C pointer arithmetic, not concatenation:
          "rows: " + 3 points 3 bytes into the literal.  Past its end it is
          undefined behaviour.  Make the left side a String. */
    printf("[%s] [%s]\n", "rows: " + 3, (String) "rows: " + 3);

    /* 2. Contains is the test. IndexOf is the code-point index, or -1.
          if (s.IndexOf(x)) is still a C condition: 0 is false and -1 is true. */
    String s = "hello";
    printf("contains hello: %d, index: %d, missing: %d\n",
           s.Contains("hello"), s.IndexOf("hello"), s.IndexOf("zzz"));

    /* 3. == compares text.  s == 0 is a null test, not a comparison with "".
          A String compared with a char * variable compares addresses and warns. */
    String a = (String) "x" + 1, b = (String) "x" + 1;
    char *p = (char *) b;
    printf("== %d, equals %d, null %d, ptr %d\n", a == b, a.Equals(b), a == 0, a == p);

    /* 4. Upper() / Lower() map one character to one: ß has no one-letter uppercase. */
    printf("%s\n", "grüße".Upper());

    /* 5. A String can't be indexed directly; cast to char * (bytes, not code points). */
    printf("byte 1: %c\n", ((char *) s)[1]);
    return 0;
}
