/* EXPECT compile-fail
 * String.Find is not a method. The position is IndexOf.
 */
int main() {
    String s = "hello";
    return s.Find("h");
}
