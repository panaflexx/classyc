class Inner { int A; String S; };
class Esc { String S; };
int main() {
    Esc e; e.S = "q\"uote\\back\nline\ttab";
    Inner bad = (Inner) json("{\"A\": 1}");
}
