/* Closure rules the compiler enforces (this file doesn't compile). */
// EXIT: 1
class Handle { int Fd; ~Handle() { } };
class Counter { Event<void()> Changed; };
int main() {
    int count = 0;
    Func<void()> bump = () => { count++; };           /* assigns to a capture */
    Handle h;
    Func<int()> peek = () => h.Fd;                    /* captures a move-only value */
    Counter a, b;
    a.Changed = b.Changed;                            /* Events can't be copied */
    return 0;
}
