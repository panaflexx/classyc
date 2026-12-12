/* Use after move is reported by a later pass, once the file has no other errors. */
// EXIT: 1
class Handle { int Fd; ~Handle() { } };
int main() {
    Handle a;
    Handle c = move a;
    return a.Fd;
}
