/* toml.h: the cyborg manifest example, accessors, writer round trip, errors. */
#include <stdio.h>
#include <errno.h>
#include "toml.h"

int fails = 0;
void check(bool ok, const char *what) { if (!ok) { printf("FAIL %s\n", what); fails++; } }

int main() {
    String src =
        "# arcade.cyproj\n"
        "name = \"arcade\"\n"
        "version = \"0.1.0\"\n"
        "sources = [\"src/**/*.cy\", 'vendor/sqlite3.c',]  # trailing comma\n"
        "[compiler]\n"
        "opt = 2\n"
        "exceptions = true\n"
        "big = 1_000_000\n"
        "hex = 0xff\n"
        "ratio = 6.5e-1\n"
        "[link]\n"
        "libs = [\n  \"m\",   # math\n  \"pthread\"\n]\n"
        "[link.linux]\n"
        "libs = [\"GL\", \"dl\"]\n"
        "[fetch.stb_image]\n"
        "url = \"https://example.org/stb_image.h\"\n"
        "[deps]\n"
        "math = { path = \"../math\" }\n"
        "[[target]]\nname = \"core\"\nkind = \"lib\"\n"
        "[[target]]\nname = \"arcade\"\nuses = [\"core\"]\n"
        "esc = \"tab\\there \\u00e9 \\\"q\\\"\"\n"
        "multi = \"\"\"\nline one\nline \\\n    two\"\"\"\n"
        "lit = '''C:\\path'''\n"
        "when = 1979-05-27T07:32:00Z\n"
        "site.\"google.com\" = true\n";
    TomlValue *doc = Toml.Parse(src);
    defer delete doc;
    check(doc.GetString("name", "") == "arcade", "name");
    check(doc.GetInt("compiler.opt", 0) == 2, "opt");
    check(doc.GetBool("compiler.exceptions", false), "exceptions");
    check(doc.GetInt("compiler.big", 0) == 1000000, "underscores");
    check(doc.GetInt("compiler.hex", 0) == 255, "hex");
    check(doc.GetFloat("compiler.ratio", 0) == 0.65, "float");
    auto srcs = doc.GetStrings("sources");
    check(srcs.Count() == 2 && srcs[1] == "vendor/sqlite3.c", "array");
    auto libs = doc.GetStrings("link.libs");
    check(libs.Count() == 2 && libs[0] == "m", "multi-line array");
    check(doc.GetStrings("link.linux.libs").Count() == 2, "sub-table");
    check(doc.GetString("fetch.stb_image.url", "").EndsWith("stb_image.h"), "dotted header");
    check(doc.GetString("deps.math.path", "") == "../math", "inline table");
    TomlValue *targets = doc.Get("target");
    check(targets != null && targets.Count() == 2, "array of tables");
    TomlValue *t1 = targets.At(1);
    check(t1.GetString("name", "") == "arcade", "[[target]] 2 name");
    check(t1.GetString("esc", "") == "tab\there \xc3\xa9 \"q\"", "escapes");
    check(t1.GetString("multi", "") == "line one\nline two", "multi-line + line-ending backslash");
    check(t1.GetString("lit", "") == "C:\\path", "literal string");
    check(t1.Get("when").Kind == TomlDateTime && t1.GetString("when", "") == "1979-05-27T07:32:00Z", "date-time");
    check(t1.Get("site").Key("google.com") != null, "quoted key with a dot");
    check(doc.GetInt("nope.nothing", 7) == 7, "default");

    /* writer round trip */
    String out = doc.ToToml();
    TomlValue *again = Toml.Parse(out);
    defer delete again;
    check(again.ToToml() == out, "writer round trip is stable");
    check(again.Get("target").At(1).GetString("multi", "") == "line one\nline two", "round trip keeps strings");

    /* errors */
    const char *bad[] = {
        "a = 1\na = 2\n",                 /* duplicate key */
        "[t]\nx=1\n[t]\n",                /* table twice */
        "a = \"open\n",                   /* unterminated */
        "a = 01\n",                       /* leading zero */
        "a = 1 b = 2\n",                  /* junk after value */
        "a = {x=1}\n[a]\n",               /* inline table extended */
        "x = [1, 2\n",                    /* unterminated array */
        "a = \"\\q\"\n",                  /* bad escape */
        "[[t]]\n[t]\n",                   /* array of tables redefined */
        "a.b = 1\n[a.b]\n",               /* dotted value then table */
    };
    for (int i = 0; i < (int) (sizeof bad / sizeof bad[0]); i++) {
        bool threw = false;
        try {
            TomlValue *v = Toml.Parse(bad[i]);
            delete v;
        } catch (TomlError e) {
            threw = true;
            if (i == 0) check(e.Row == 2, "error row");
        }
        if (!threw) { printf("FAIL no error for case %d\n", i); fails++; }
    }
    printf("%s\n", fails ? "FAILED" : "toml ok");
    return fails;
}
