/* Test 134: Complex string manipulation and encoding edge cases */
#include <stdio.h>

int main() {
    // Various Unicode scenarios
    String ascii = "hello";
    String latin1 = "café";
    String cyrillic = "привет";
    String cjk = "你好世界";
    String emoji = "🎉🎊🎈";
    String mixed = "Hello 世界 😊 café";

    printf("ascii: len=%zu '%s'\n", ascii.Length(), ascii);
    printf("latin1: len=%zu '%s'\n", latin1.Length(), latin1);
    printf("cyrillic: len=%zu '%s'\n", cyrillic.Length(), cyrillic);
    printf("cjk: len=%zu '%s'\n", cjk.Length(), cjk);
    printf("emoji: len=%zu '%s'\n", emoji.Length(), emoji);
    printf("mixed: len=%zu '%s'\n", mixed.Length(), mixed);

    // IndexOf with Unicode (code points, or -1)
    printf("index 世: %d\n", mixed.IndexOf("世"));
    printf("index 😊: %d\n", mixed.IndexOf("😊"));
    printf("index xyz: %d\n", mixed.IndexOf("xyz"));

    // Replace with Unicode
    String replaced = mixed.Replace("世界", "World").Replace("😊", ":)");
    printf("replaced: '%s'\n", replaced);

    // Substr with Unicode (byte-based)
    String sub = mixed.Substr(0, 10);
    printf("substr(0,10): '%s'\n", sub);

    // Split/Join with Unicode
    String csv = "a,b,c,世界,😊";
    auto parts = csv.Split(",");
    printf("split parts: %d\n", parts->Count());
    for (auto p in parts) printf("  '%s'\n", p);
    String joined = parts->Join("|");
    printf("joined: '%s'\n", joined);

    // Upper/Lower with Unicode
    String upper = mixed.Upper();
    String lower = mixed.Lower();
    printf("upper: '%s'\n", upper);
    printf("lower: '%s'\n", lower);

    // Trim with Unicode whitespace
    String with_spaces = "  \t\n  hello  \n\t  ";
    String trimmed = with_spaces.Trim();
    printf("trimmed: '%s' (len=%zu)\n", trimmed, trimmed.Length());

    return 0;
}
