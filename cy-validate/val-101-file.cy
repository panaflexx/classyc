/* val-101-file.cy — file.h audit regression tests.
 *
 * Covers: WriteText/AppendText null-data protection, File.Copy self/hardlink
 * protection + permission preservation + partial cleanup, Open default mode /
 * OpenOrThrow / IsOpen / ErrNo, SeekStart/SeekEnd, non-seekable stream Size/Eof,
 * ReadLine/EachLine/EachChunk edge cases, Path.Match vs Glob dot-dir rules,
 * trailing ** globs, ChangeExtension without dot, Dir.RemoveAll root/dot and
 * symlink safety, and null-path guards.
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <errno.h>
#include <unistd.h>
#include <sys/stat.h>
#include "file.h"

int passed = 0, failed = 0;
void check(int ok, const char *what) {
    printf("  %s  %s\n", ok ? "PASS" : "FAIL", what);
    if (ok) passed++; else failed++;
}

int line_cb(char *line, int lineno, void *ctx) {
    int *sum = (int *)ctx;
    *sum += lineno + (int)strlen(line);
    return lineno < 2;   /* stop after line 2 */
}

int chunk_cb(char *chunk, int len, void *ctx) {
    int *total = (int *)ctx;
    *total += len;
    return 1;
}

void test_write_and_copy_safety(String root) {
    String p = root + "/keep.txt";
    check(File.WriteText(p, "precious") == 0, "WriteText creates file");
    check(File.WriteText(p, (String)null) == -1 && File.ReadText(p) == "precious",
          "WriteText(null data) fails without truncating");
    check(File.AppendText(p, (String)null) == -1 && File.ReadText(p) == "precious",
          "AppendText(null data) fails without appending");

    check(File.Copy(p, p) == -1 && File.ReadText(p) == "precious",
          "Copy onto itself fails without truncating");
    String hard = root + "/hard.txt";
    check(link(p, hard) == 0, "create hard link");
    check(File.Copy(p, hard) == -1 && File.ReadText(p) == "precious",
          "Copy onto a hard link of itself fails without truncating");

    chmod(p, 0640);
    String dst = root + "/copy.txt";
    struct stat st;
    check(File.Copy(p, dst) == 0 && File.ReadText(dst) == "precious"
          && stat(dst, &st) == 0 && (st.st_mode & 0777) == 0640,
          "Copy preserves contents and permission bits");
    check(File.Copy(root + "/missing", root + "/no_copy") == -1 && !File.Exists(root + "/no_copy"),
          "Copy of missing source creates no destination");
}

void test_handles(String root) {
    String p = root + "/lines.txt";
    File.WriteText(p, "one\r\n\r\nthree");

    owned auto f = File.Open(p);   // default mode "r"
    check(f.IsOpen && f.Ok() && f.ErrNo == 0, "Open default mode + IsOpen/Ok/ErrNo");
    check(f.Size() == 12 && f.Pos() == 0, "Size keeps position");
    String l1 = f.ReadLine();
    String l2 = f.ReadLine();
    String l3 = f.ReadLine();
    check(l1 == "one" && l2 == "" && l3 == "three" && f.ReadLine() == null,
          "ReadLine handles CRLF, empty lines, and no final newline");
    check(f.Eof() == 1, "Eof at end of file");

    check(f.SeekStart(4) == 0 && f.Pos() == 4, "SeekStart");
    check(f.SeekEnd(-5) == 0 && f.Pos() == 7, "SeekEnd negative offset");
    String tail = f.ReadAll();
    check(tail == "three" && f.Eof() == 1, "ReadAll from seek position");

    int sum = 0;
    f.EachLine(line_cb, &sum);
    check(sum == (1 + 3) + (2 + 0), "EachLine visits empty lines and stops early");

    int bytes = 0;
    f.EachChunk(chunk_cb, &bytes, 4);
    check(bytes == 12, "EachChunk rewinds and delivers all bytes");
    f.EachLine(null, null);   // null callback is a safe no-op
    f.Close();
    check(!f.IsOpen && !f.Ok(), "Close clears IsOpen/Ok");

    owned auto bad = File.Open(root + "/missing");
    check(!bad.IsOpen && bad.ErrNo == ENOENT, "failed Open records ErrNo");
    int threw = 0;
    try { owned auto g = File.OpenOrThrow(root + "/missing"); }
    catch (IOException e) { threw = !e.Message.Empty(); }
    check(threw, "OpenOrThrow throws IOException");
    owned auto ok = File.OpenOrThrow(p);
    check(ok.IsOpen && ok.ReadLine() == "one", "OpenOrThrow returns open handle");

    /* Non-seekable stream (pipe): Size/Eof must not seek or corrupt reading. */
    FILE *pipe = popen("printf 'hi'", "r");
    File *pf = new File(pipe, 0);
    int size_ok = pf.Size() == -1;
    String all = pf.ReadAll();
    int eof_ok = pf.Eof() == 1;
    pf.Handle = null;   // detach so pclose (not fclose) reaps the child
    delete pf;
    pclose(pipe);
    check(size_ok && all == "hi" && eof_ok, "non-seekable stream Size/Eof/ReadAll");
}

void test_globs_and_paths(String parent) {
    String root = parent + "/globs";
    Dir.CreateAll(root + "/.hdir");
    Dir.CreateAll(root + "/sub/.inner");
    File.WriteText(root + "/.dot.cy", "x");
    File.WriteText(root + "/a.cy", "x");
    File.WriteText(root + "/.hdir/x.cy", "x");
    File.WriteText(root + "/sub/b.cy", "x");
    File.WriteText(root + "/sub/.inner/c.cy", "x");

    check(!Path.Match("**/*.cy", ".hdir/x.cy") && !Path.Match("**/*.cy", "sub/.inner/c.cy"),
          "Match ** does not cross hidden directories");
    check(Path.Match("**/.hdir/*.cy", ".hdir/x.cy") && Path.Match("sub/.*/*.cy", "sub/.inner/c.cy"),
          "Match explicit dot segments still match");
    check(!Path.Match("*.cy", ".dot.cy") && Path.Match(".*", ".dot.cy"),
          "Match FNM_PERIOD rules");
    check(!Path.Match("**/*.cy", ".dot.cy"),
          "* after ** still skips hidden files");

    auto all = Path.Glob(root, "**/*.cy");
    check(all.Count() == 2 && all[0] == "a.cy" && all[1] == "sub/b.cy",
          "Glob **/*.cy skips hidden files/dirs (consistent with Match)");

    auto star = Path.Glob(root, "sub/**");
    check(star.Count() == 1 && star[0] == "sub/b.cy", "Glob trailing ** under sub");

    auto everything = Path.Glob(root, "**");
    /* .dot.cy, .hdir, sub/.inner are hidden -> a.cy, sub, sub/b.cy */
    check(everything.Count() == 3 && everything[0] == "a.cy"
          && everything[1] == "sub" && everything[2] == "sub/b.cy",
          "Glob trailing ** lists non-hidden files and dirs");

    check(Path.ChangeExtension("x/y.cy", "o") == "x/y.o"
          && Path.ChangeExtension("x/y.cy", ".o") == "x/y.o"
          && Path.ChangeExtension("x/y", "o") == "x/y.o"
          && Path.ChangeExtension("x/y.cy", "") == "x/y",
          "ChangeExtension accepts dotless ext and removal");
}

void test_dir_and_null_safety(String root) {
    String outside = root + "/outside";
    Dir.CreateAll(outside);
    File.WriteText(outside + "/safe.txt", "keep");
    String victim = root + "/victim";
    Dir.CreateAll(victim + "/nested");
    File.WriteText(victim + "/nested/f.txt", "x");
    check(symlink(outside, victim + "/nested/link") == 0, "create symlink to outside dir");

    check(Dir.RemoveAll(victim) == 0 && !File.Exists(victim)
          && File.ReadText(outside + "/safe.txt") == "keep",
          "RemoveAll unlinks symlinks without following them");

    check(Dir.RemoveAll("") == -1 && Dir.RemoveAll(".") == -1 && Dir.RemoveAll("..") == -1
          && Dir.RemoveAll("/") == -1 && Dir.RemoveAll(root + "/.") == -1
          && Dir.RemoveAll(root + "/outside/..") == -1 && File.IsDir(root),
          "RemoveAll refuses empty, dot, dot-dot, and root paths");

    String null_p = null;
    owned auto nf = File.Open(null_p);
    check(!nf.Ok() && nf.ErrNo == EINVAL, "Open(null) returns closed handle with EINVAL");
    check(File.ReadText(null_p) == null && !File.Exists(null_p) && !File.IsFile(null_p)
          && !File.IsDir(null_p) && File.SizeOf(null_p) == -1 && File.ModTime(null_p) == 0,
          "stat/read helpers handle null path");
    check(File.RemoveFile(null_p) == -1 && File.Rename(null_p, "x") == -1
          && File.Rename("x", null_p) == -1 && File.Copy(null_p, "x") == -1,
          "mutating helpers handle null path");
    check(Dir.Entries(null_p).Count() == 0 && Dir.CreateAll(null_p) == -1
          && Dir.Remove(null_p) == -1 && Dir.Change(null_p) == -1
          && Path.Glob(root, null_p).Count() == 0 && !Path.Match(null_p, "x"),
          "Dir/Path helpers handle null path");

    String cwd = Dir.Current();
    check(!cwd.Empty() && cwd.StartsWith("/")
          && Dir.Change(root) == 0 && Dir.Current() == Path.Absolute(root)
          && Dir.Change(cwd) == 0 && Dir.Current() == cwd,
          "Dir.Current / Dir.Change round-trip");
}

int main() {
    String root = "/tmp/cy-val101-file-test";
    Dir.RemoveAll(root);
    check(Dir.CreateAll(root) == 0, "CreateAll test root");
    test_write_and_copy_safety(root);
    test_handles(root);
    test_globs_and_paths(root);
    test_dir_and_null_safety(root);
    check(Dir.RemoveAll(root) == 0 && !File.Exists(root), "RemoveAll cleans test root");
    printf("\n%d passed, %d failed\n", passed, failed);
    return failed;
}
