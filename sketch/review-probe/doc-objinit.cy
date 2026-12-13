#include <stdio.h>
class Point { int X, Y; Point() { X = 0; Y = 0; } Point(int x, int y) { X = x; Y = y; } };
class ServerCfg { String Host; int Port; String Label { get; set; } ServerCfg(String h) { Host = h; Port = 80; } };
int main() {
Point *z = new Point(0, 0) { .Y = 9 }; Point *w = new Point { .X = 3, .Y = 4 };
auto p = Point() { .X = 3, .Y = 4 }; auto q = Point { .X = 5, .Y = 6 };
auto cfg = ServerCfg("api") { .Port = 8443, .Label = "v2" };
printf("%d %d %d %d %d %s %d %s\n", z->Y, w->X, p.Y, q.X, cfg.Port, cfg.Label, cfg.Port, cfg.Host);
delete z; delete w; return 0; }
