/* oop-3d-trace-segv.cy — wild-pointer write three calls deep (console demo).
 * The null guard does not cover non-null bad addresses, so this is a real
 * SIGSEGV.
 *   ./bin/classyc -g -I include sketch/oop-3d-trace-segv.cy -eg
 * Expect exit 139 (SIGSEGV) after, on stderr:
 *   === ClassyC Stack Trace ===
 *   Signal: Segmentation fault (SIGSEGV) at 0x0000000000000010
 *
 *     at Point.Poke(Point* this, long addr)  [oop-3d-trace-segv.cy:18]
 *     at scribble(Point* pt, long addr)  [oop-3d-trace-segv.cy:20]
 *     at main()  [oop-3d-trace-segv.cy:24]
 *   === End Stack Trace ===
 */
#include <stdio.h>
class Point {
    int X, Y;
    Point(int x, int y) { X = x; Y = y; }
    int Poke(long addr) { int *p = (int *) addr; *p = X + Y; return *p; }
};
int scribble(Point *pt, long addr) { return pt.Poke(addr); }
int main() {
    printf("starting\n");
    unowned Point *pt = new Point(1, 2);
    return scribble(pt, 16);
}
