/* Object initializers (05-classes). */
#include <stdio.h>

class Point {
    int X, Y;
    Point() { X = 0; Y = 0; }
    Point(int x, int y) { X = x; Y = y; }
};

class ServerCfg {
    String Host; int Port;
    String Label { get; set; }
    ServerCfg(String host) { Host = host; Port = 80; }
};

int main() {
    Point *z = new Point(0, 0) { .Y = 9 };
    Point *w = new Point { .X = 3, .Y = 4 };
    auto p   = Point() { .X = 3, .Y = 4 };
    auto q   = Point { .X = 5, .Y = 6 };
    auto cfg = ServerCfg("api") { .Port = 8443, .Label = "v2" };
    printf("z=%d,%d w=%d,%d p=%d,%d q=%d,%d\n", z->X, z->Y, w->X, w->Y, p.X, p.Y, q.X, q.Y);
    printf("cfg=%s:%d %s\n", cfg.Host, cfg.Port, cfg.Label);
    delete z; delete w;
    return 0;
}
