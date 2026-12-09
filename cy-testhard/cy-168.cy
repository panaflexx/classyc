/* Test 168: Lambdas nested ten deep, each capturing a String */
#include <stdio.h>
int main() {
    String s0 = "a";
    Func<String()> f = () => {
        String s1 = s0 + "b";
        Func<String()> g = () => {
            String s2 = s1 + "c";
            Func<String()> h = () => {
                String s3 = s2 + "d";
                Func<String()> i = () => {
                    String s4 = s3 + "e";
                    Func<String()> j = () => {
                        String s5 = s4 + "f";
                        Func<String()> k = () => s5 + "g";
                        return k();
                    };
                    return j();
                };
                return i();
            };
            return h();
        };
        return g();
    };
    for (int r = 0; r < 100; r++) f();
    printf("%s\n", f());
    return 0;
}
