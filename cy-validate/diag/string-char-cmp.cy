/* String compared with char * compares addresses and warns.
   A cast picks the rule. A literal, two char *, and a null test stay quiet. */
int main() {
    String t = "abc";
    char *p = "abc";
    char buf[] = "abc";
    int a = t == p;                 /* WARN */
    int b = p != t;                 /* WARN */
    int c = t < p;                  /* WARN */
    int d = t == (String) p;
    int e = (char *) t == p;
    int f = t == "abc";
    int g = p == "abc";
    int h = t == null;
    int i = buf == t;               /* WARN */
    return a + b + c + d + e + f + g + h + i;
}
