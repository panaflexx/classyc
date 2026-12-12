/* bugs/024-cleanup-skipped-on-throw.cy
 *
 * When an exception leaves a scope, only `defer delete p` (and `owned`
 * bindings) are cleaned up.  Every other `defer` (a call, an expression, a
 * block) and the destructor of every class value on the stack is skipped,
 * so files, locks and List buffers leak on a throw.  C# runs `finally` and
 * `using`/Dispose on the way out; C++ runs destructors.
 *
 * Each case below counts what ran.  Besides "it should run", there are
 * cases that must NOT run (a defer registered after the throw point, a scope
 * already left normally) so a fix can't over-run either, and an order check.
 *
 * Expected output: every line PASS, exit 0.   Found 2026-12-11.
 */
#include <stdio.h>
#include <string.h>
#include <malloc.h>
#include "list.h"

int passed = 0, failed = 0;
void check(int ok, const char *what) {
    printf("  %s  %s\n", ok ? "PASS" : "FAIL", what);
    if (ok) passed++; else failed++;
}

long heap() { struct mallinfo2 m = mallinfo2(); return (long) m.uordblks; }

int released = 0, dtors = 0, field_dtors = 0, ticks = 0;
char order[64];
void release(int *n) { (*n)++; }
void note(const char *s) { strcat(order, s); }

class Guard { int Id; Guard() { } ~Guard() { dtors++; } };
class Part { int V; ~Part() { field_dtors++; } };
class Whole { Part P; int W; ~Whole() { dtors++; } };
int boxes = 0;
class Box { int V; ~Box() { boxes++; } };

/* ---- throwers ---- */
void boom() { throw new RuntimeException("boom"); }

void defer_call() { defer release(&released); boom(); }
void defer_expr() { defer ticks++; boom(); }
void defer_block() { defer { ticks += 10; released++; } boom(); }
void stack_value() { Guard g = Guard(); boom(); }
void stack_value_default() { Guard g; boom(); }
void nested_field() { Whole w = Whole(); boom(); }
void stack_list() { auto xs = List<long>(); for (int i = 0; i < 100; i++) xs.Add(i); boom(); }

void deep3() { Guard g = Guard(); defer release(&released); boom(); }
void deep2() { Guard g = Guard(); defer release(&released); deep3(); }
void deep1() { Guard g = Guard(); defer release(&released); deep2(); }

void in_loop() { for (int i = 0; i < 3; i++) { defer release(&released); if (i == 1) boom(); } }
void in_block() { { Guard g = Guard(); defer release(&released); boom(); } }

void null_trap() { defer release(&released); Guard g = Guard(); Box *b = 0; b.V = 1; }
void oob_trap() { defer release(&released); auto xs = List<int>(); xs.Add(1); int v = xs[5]; }

void rethrow_mid() {
    Guard g = Guard();
    defer release(&released);
    try { boom(); } catch (Exception e) { throw; }
}

void ordered() {
    defer note("1");
    Guard g = Guard();
    defer note("2");
    { defer note("3"); boom(); }
}

void not_reached() { defer release(&released); boom(); defer ticks += 100; }
void scope_left() { { defer ticks += 1000; } { Guard g = Guard(); } boom(); }

void control_defer_delete() { Box *b = new Box(); defer delete b; boom(); }
void control_owned() { owned auto b = new Box(); boom(); }

/* Run F, which must throw; report whether it was caught. */
int run(void (*f)()) { try { f(); } catch (Exception e) { return 1; } return 0; }

int main() {
    printf("-- defer forms --\n");
    released = 0; check(run(defer_call) && released == 1, "A  defer release(&n): call");
    ticks = 0;    check(run(defer_expr) && ticks == 1, "B  defer ticks++: expression");
    ticks = 0; released = 0;
    check(run(defer_block) && ticks == 10 && released == 1, "C  defer { ... }: block");

    printf("-- stack class values --\n");
    dtors = 0; check(run(stack_value) && dtors == 1, "D  Guard g = Guard(): destructor");
    dtors = 0; check(run(stack_value_default) && dtors == 1, "E  Guard g;: destructor");
    dtors = 0; field_dtors = 0;
    check(run(nested_field) && dtors == 1 && field_dtors == 1, "F  by-value field's destructor too");
    {
        long before;
        run(stack_list);
        before = heap();
        for (int i = 0; i < 100; i++) run(stack_list);
        check(heap() - before < 100 * 100 * (long) sizeof(long) / 4, "G  List<long> on the stack: buffer freed");
    }

    printf("-- where the throw comes from --\n");
    dtors = 0; released = 0;
    check(run(deep1) && dtors == 3 && released == 3, "H  thrown 3 frames down: every frame cleaned");
    released = 0; check(run(in_loop) && released == 2, "I  defer in a loop body (2nd iteration throws)");
    dtors = 0; released = 0;
    check(run(in_block) && dtors == 1 && released == 1, "J  inner block scope");
    dtors = 0; released = 0;
    check(run(null_trap) && dtors == 1 && released == 1, "K  runtime trap: NullException");
    released = 0; check(run(oob_trap) && released == 1, "L  runtime trap: OutOfBoundsException");
    dtors = 0; released = 0;
    check(run(rethrow_mid) && dtors == 1 && released == 1, "M  catch + rethrow in between");

    printf("-- order, and what must not run --\n");
    order[0] = 0; dtors = 0;
    check(run(ordered) && strcmp(order, "321") == 0 && dtors == 1, "N  reverse order: 3, 2, (~Guard), 1");
    ticks = 0; released = 0;
    check(run(not_reached) && released == 1 && ticks == 0, "O  a defer after the throw doesn't run");
    ticks = 0; dtors = 0;
    check(run(scope_left) && ticks == 1000 && dtors == 1, "P  a scope already left doesn't run again");

    printf("-- controls (already work) --\n");
    {
        boxes = 0; check(run(control_defer_delete) && boxes == 1, "Q  defer delete p");
        boxes = 0; check(run(control_owned) && boxes == 1, "R  owned auto p = new ...");
    }

    printf("\n%d passed, %d failed\n", passed, failed);
    return failed == 0 ? 0 : 1;
}
