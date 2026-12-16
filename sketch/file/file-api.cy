/* file.h: File / Dir / Path, String results, globbing. */
#include <stdio.h>
#include "file.h"

int fails = 0;
void check(bool ok, const char *what) { if (!ok) { printf("FAIL %s\n", what); fails++; } }

int count_cb(char *line, int n, void *ctx) { *(int *) ctx = n; return 1; }

int main() {
    String root = "/tmp/cy-file-api-test";
    Dir.RemoveAll(root);
    check(Dir.CreateAll(root + "/src/sub/deep") == 0, "CreateAll");
    check(Dir.Exists(root + "/src/sub"), "Dir.Exists");
    check(File.WriteText(root + "/src/main.cy", "int main() { return 0; }\n") == 0, "WriteText");
    File.WriteText(root + "/src/sub/a.cy", "a\r\nb\nc");
    File.WriteText(root + "/src/sub/deep/b.cy", "b");
    File.WriteText(root + "/src/sub/deep/skip.c", "c");
    File.WriteText(root + "/src/.hidden.cy", "h");
    File.WriteText(root + "/src/main_test.cy", "t");

    String text = File.ReadText(root + "/src/main.cy");
    check(text != null && text.StartsWith("int main"), "ReadText");
    check(File.ReadText(root + "/nope") == null, "ReadText missing is null");
    check(File.AppendText(root + "/src/main.cy", "// more\n") == 0, "AppendText");
    check(File.ReadText(root + "/src/main.cy").EndsWith("// more\n"), "appended");
    check(File.IsFile(root + "/src/main.cy") && !File.IsFile(root + "/src"), "IsFile");
    check(File.IsDir(root + "/src") && File.Exists(root + "/src"), "IsDir/Exists dir");
    check(File.SizeOf(root + "/src/sub/deep/b.cy") == 1, "SizeOf");
    check(File.ModTime(root + "/src/main.cy") > 0 && File.ModTime(root + "/nope") == 0, "ModTime");
    check(File.Copy(root + "/src/sub/a.cy", root + "/copy.txt") == 0 && File.ReadText(root + "/copy.txt") == "a\r\nb\nc", "Copy");
    check(File.Rename(root + "/copy.txt", root + "/moved.txt") == 0 && File.IsFile(root + "/moved.txt") && !File.Exists(root + "/copy.txt"), "Rename");

    File *f = File.Open(root + "/src/sub/a.cy", "r");
    defer delete f;
    check(f.Ok(), "Open");
    String l1 = f.ReadLine();
    String l2 = f.ReadLine();
    String l3 = f.ReadLine();
    check(l1 == "a" && l2 == "b" && l3 == "c" && f.ReadLine() == null, "ReadLine with CRLF and no final newline");
    int n = 0;
    f.EachLine(count_cb, &n);
    check(n == 3, "EachLine");
    f.Seek(0, 0);
    check(f.ReadAll() == "a\r\nb\nc", "ReadAll");
    File *bad = File.Open(root + "/nope", "r");
    defer delete bad;
    check(!bad.Ok() && bad.ReadAll() == null && bad.ReadLine() == null, "bad open");

    auto names = Dir.Entries(root + "/src");
    check(names.Count() == 4 && names[0] == ".hidden.cy" && names[3] == "sub", "Entries sorted");

    check(Path.Join("a", "b") == "a/b" && Path.Join("a/", "b") == "a/b" && Path.Join("a", "/b") == "/b" && Path.Join("", "b") == "b", "Join");
    check(Path.DirName("a/b/c.cy") == "a/b" && Path.DirName("c") == "." && Path.DirName("/c") == "/" && Path.DirName("a/b/") == "a", "DirName");
    check(Path.BaseName("a/b/c.cy") == "c.cy" && Path.BaseName("a/b/") == "b", "BaseName");
    check(Path.Extension("a/c.tar.gz") == ".gz" && Path.Extension(".bashrc") == "" && Path.Extension("a.b/c") == "", "Extension");
    check(Path.Stem("a/c.tar.gz") == "c.tar" && Path.ChangeExtension("x/y.cy", ".o") == "x/y.o", "Stem/ChangeExtension");
    check(Path.Normalize("a/./b/../c//d/") == "a/c/d" && Path.Normalize("../x/..") == ".." && Path.Normalize("/a/../..") == "/" && Path.Normalize("") == ".", "Normalize");
    check(Path.Relative("/a/b/c", "/a/x") == "../b/c" && Path.Relative("/a", "/a") == ".", "Relative");
    check(Path.Match("src/**/*.cy", "src/main.cy") && Path.Match("src/**/*.cy", "src/sub/deep/b.cy"), "Match **");
    check(!Path.Match("src/**/*.cy", "src/sub/deep/skip.c") && !Path.Match("src/*.cy", "src/.hidden.cy"), "Match negative");
    check(Path.Match("**/*_test.cy", "src/main_test.cy"), "Match leading **");

    auto hits = Path.Glob(root, "src/**/*.cy");
    check(hits.Count() == 4, "Glob count");
    check(hits.Count() == 4 && hits[0] == "src/main.cy" && hits[1] == "src/main_test.cy" && hits[2] == "src/sub/a.cy" && hits[3] == "src/sub/deep/b.cy", "Glob order");
    check(Path.Glob(root, "src/main.cy").Count() == 1 && Path.Glob(root, "src/none.cy").Count() == 0, "Glob plain names");
    check(Path.Glob(root, "src/.*").Count() == 1, "Glob names a hidden file");

    check(Dir.RemoveAll(root) == 0 && !File.Exists(root), "RemoveAll");
    check(Dir.RemoveAll(root) == 0, "RemoveAll missing");
    printf("%s\n", fails ? "FAILED" : "file ok");
    return fails;
}
