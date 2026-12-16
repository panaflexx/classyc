class Inner { int A; String S; };
int main() {
    Inner bad = (Inner) json("{\"A\": 1}");
}
