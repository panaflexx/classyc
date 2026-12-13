/* Named arguments are for constructors only (this file doesn't compile). */
// EXIT: 1
#include <stdio.h>

int mk(int host = 1, int port = 2) { return host * 100 + port; }

int main() {
    printf("%d\n", mk(port = 9000));   /* not a named argument: `port` is undeclared */
    return 0;
}
