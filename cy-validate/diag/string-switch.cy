/* string-switch.cy — a String switch takes string-literal cases.
   A char * switch is still rejected.  A legal String switch and a legal
   integer switch draw no diagnostic. */
#include <stdio.h>

int main () {
    char *p = "a";
    String s = "go";
    String t = "ok";
    switch (p) {                                          /* WARN */
    case "a": break;                                      /* WARN */
    }
    switch (s) {
    case "go": break;
    case 0: break;                                        /* WARN */
    case s: break;                                        /* WARN */
    case "a" ... "z": break;                              /* WARN */
    case (String) "go": break;                            /* WARN */
    default: break;
    }
    switch (t) {
    case "ok": break;
    default: break;
    }
    switch (1) {
    case 1: break;
    default: break;
    }
    return 0;
}
