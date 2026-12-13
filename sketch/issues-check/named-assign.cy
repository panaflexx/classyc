/* EXPECT run
 * port = 9000 is a named argument only in new T(...).
 * Elsewhere it is a C assignment expression, and the compiler warns.
 */
#include <stdio.h>

int mk(int host = 1, int port = 2) { return host * 100 + port; }

class Endpoint {
    int Host;
    int Port;
    Endpoint(int host = 1, int port = 2) { Host = host; Port = port; }
};

int main() {
    int port = 5;
    int r = mk(port = 9000);
    printf("r=%d port=%d\n", r, port);

    port = 5;
    Endpoint *e = new Endpoint(port = 9000);
    printf("new host=%d portfield=%d local=%d\n", e.Host, e.Port, port);
    delete e;

    port = 5;
    Endpoint v = Endpoint(port = 9000);
    printf("val host=%d portfield=%d local=%d\n", v.Host, v.Port, port);
    return 0;
}
