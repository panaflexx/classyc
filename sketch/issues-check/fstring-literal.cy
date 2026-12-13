/* EXPECT compile-fail */
int main() {
    int tls = 1;
    String s = f"{tls ? "https" : "http"}";
    return s.Length();
}
