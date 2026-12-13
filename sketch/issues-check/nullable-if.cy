/* EXPECT compile-fail
 * if (opt) on a T? is a compile error.
 */
int main() {
    int? x = 0;
    if (x) return 1;
    return 0;
}
