/* 065: destructors that were skipped.
 *
 * - A class reachable only through a fixed-array field (`class Outer
 *   { C arr[2]; }`) had its destructor pruned by midopt as unused, so
 *   deleting an Outer ran no ~C at all.
 * - A global class value defined after the function that uses it (through
 *   an `extern` declaration) was never registered for destruction at exit:
 *   the "does this function use a destructible global" test only knew the
 *   globals generated so far.
 * main returns 1; the late global's destructor, run at exit, turns that into
 * a pass, so the test fails if it never runs. */
#include <stdio.h>
#include <stdlib.h>

static int dtors = 0;
class C {
    int x;
    ~C () {
        dtors++;
        if (this->x == 3) {               /* the late global, at exit */
            printf (dtors == 3 ? "ok\n" : "FAIL %d destructors\n", dtors);
            fflush (stdout);
            _Exit (dtors == 3 ? 0 : 1);
        }
    }
};
class Outer { C arr[2]; };

extern C late;

int main () {
    Outer *o = new Outer ();
    o->arr[0].x = 1;
    o->arr[1].x = 2;
    delete o;
    if (dtors != 2) { printf ("FAIL delete Outer ran %d ~C (want 2)\n", dtors); return 1; }
    late.x = 3;
    return 1;                     /* unless ~C of `late` runs at exit */
}

C late;
