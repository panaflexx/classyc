/* Default parameter values and named constructor arguments (02-language). */
#include <stdio.h>

String url(String host = "127.0.0.1", int port = 8080, bool tls = false) {
    String scheme = tls ? "https" : "http";
    return f"{scheme}://{host}:{port}";
}

class Endpoint {
    String Host; int Port;
    Endpoint(String host = "localhost", int port = 80) { Host = host; Port = port; }
};

class Base { virtual int Size(int n = 1) { return n; } virtual ~Base() { } };
class Big : Base { override int Size(int n = 100) { return n * 2; } };

int main() {
    printf("%s\n", url());                    /* http://127.0.0.1:8080 */
    printf("%s\n", url("api.io", 443, true)); /* https://api.io:443 */
    Endpoint ep;                              /* the all-defaulted constructor runs */
    Endpoint *p = new Endpoint(port = 9000);  /* named arg; host keeps its default */
    printf("%s:%d %s:%d\n", ep.Host, ep.Port, p->Host, p->Port);
    delete p;

    /* a virtual call uses the defaults of the static type */
    Big *g = new Big();
    Base *b = g;
    printf("Big*: %d  Base*: %d\n", g->Size(), b->Size());
    delete g;
    return 0;
}
