/* file.h — files, directories and paths for ClassyC (header-only)
 *
 *   String text = File.ReadText("config.toml");   // null when unreadable
 *   File.WriteText("out.txt", text);              // 0, or -1 on error (null data -> -1, file untouched)
 *   File.IsFile(p)  File.IsDir(p)  File.Exists(p)  File.SizeOf(p)  File.ModTime(p)
 *
 *   owned auto f = File.Open("data.txt");         // mode defaults to "r"; check f.IsOpen / f.Ok()
 *   owned auto g = File.OpenOrThrow("in.bin", "rb"); // throws IOException on failure
 *   String line;
 *   while ((line = f.ReadLine()) != null) ...     // null at the end or on read error
 *   f.SeekStart(0);  f.SeekEnd(0);                // or f.Seek(off, SEEK_SET / SEEK_CUR / SEEK_END)
 *
 *   Dir.CreateAll("build/debug");                 // mkdir -p
 *   auto names = Dir.Entries("src");              // sorted, no . and .. (empty on error)
 *   Dir.RemoveAll("build");                       // rm -r (doesn't follow links; refuses / . ..)
 *
 *   Path.Join("src", "main.cy")                   // "src/main.cy"
 *   Path.DirName("a/b/c.cy")  Path.BaseName(..)  Path.Extension(..) // "a/b" "c.cy" ".cy"
 *   Path.ChangeExtension("a/b.cy", "o")          // "a/b.o" (leading dot optional)
 *   Path.Normalize("a/./b/../c")                  // "a/c"
 *   auto hits = Path.Glob(".", "src/**\/*.cy");     // sorted, relative to the base; ** skips dot-dirs
 *
 * Results are Strings: nothing to free.  Every method takes a String (a
 * char * converts; null paths fail safely with EINVAL instead of crashing).
 * Methods that can fail return 0 for success and -1 for failure, with errno
 * set, as the C calls they wrap.
 */

#ifndef FILE_H
#define FILE_H

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <errno.h>
#include <fnmatch.h>
#include <sys/stat.h>
#include <sys/types.h>
#include <dirent.h>
#include <unistd.h>
#include <limits.h>
#include "list.h"

/* Growable byte buffer the readers build Strings in. */
class FileBuf {
    char *Data;
    long Len;
    long Cap;
    FileBuf() { Data = null; Len = 0; Cap = 0; }
    ~FileBuf() { free(Data); }
    /* Throws on overflow or OOM (like TomlBuf) rather than silently
       truncating lines in ReadLine / EachLine. */
    bool Reserve(long extra) {
        if (extra < 0 || Len > LONG_MAX - extra - 1)
            throw new RuntimeException("file too large");
        long need = Len + extra + 1;
        if (need <= Cap) return true;
        long c = Cap == 0 ? 256 : Cap;
        while (need > c) {
            if (c > LONG_MAX / 2) { c = need; break; }
            c = c * 2;
        }
        char *p = (char *) realloc(Data, (size_t) c);
        if (!p) throw new RuntimeException("out of memory");
        Data = p;
        Cap = c;
        return true;
    }
    void Push(char ch) { Reserve(1); Data[Len++] = ch; Data[Len] = 0; }
    String ToString() { return String.Copy(Data ? Data : "", (int) Len); }
};

class File {
    FILE *Handle;   /* the C stream; null when closed or not opened */
    int Error;      /* errno from the open, 0 when it worked */

    File(FILE *fp, int err) {
        Handle = fp;
        Error = err;
    }

    ~File() {
        if (Handle) {
            fclose(Handle);
            Handle = null;
        }
    }

    /* ---- whole files ---- */

    /* Open PATH with an fopen MODE (default "r").  Always returns an
       object: Ok() / IsOpen says whether the open worked. */
    static File *Open(String path, String mode = "r") {
        if (!path.HasValue || !mode.HasValue) return new File(null, EINVAL);
        FILE *fp = fopen(path, mode);
        return new File(fp, fp ? 0 : errno);
    }

    /* Like Open, but throws IOException on failure. */
    static File *OpenOrThrow(String path, String mode = "r") {
        if (!path.HasValue || !mode.HasValue)
            throw new IOException("open: invalid path or mode");
        FILE *fp = fopen(path, mode);
        if (!fp) throw new IOException(f"open '{path}': {strerror(errno)}");
        return new File(fp, 0);
    }

    /* The whole file as a String, or null when it can't be read. */
    static String ReadText(String path) {
        if (!path.HasValue) { errno = EINVAL; return null; }
        FILE *fp = fopen(path, "rb");
        if (!fp) return null;
        FileBuf b;
        char chunk[16384];
        size_t n;
        while ((n = fread(chunk, 1, sizeof chunk, fp)) > 0) {
            b.Reserve((long) n);
            memcpy(b.Data + b.Len, chunk, n);
            b.Len += (long) n;
            b.Data[b.Len] = 0;
        }
        int bad = ferror(fp);
        fclose(fp);
        if (bad) return null;
        return b.ToString();
    }

    /* Write DATA to PATH, creating or replacing it.  0, or -1 on error.
       A null PATH or DATA fails with EINVAL *before* truncating PATH. */
    static int WriteText(String path, String data) {
        if (!path.HasValue || !data.HasValue) { errno = EINVAL; return -1; }
        FILE *fp = fopen(path, "wb");
        if (!fp) return -1;
        size_t n = strlen(data);
        int bad = n > 0 && fwrite((const char *) data, 1, n, fp) != n;
        if (fclose(fp) != 0) bad = 1;
        return bad ? -1 : 0;
    }

    /* Append DATA to PATH, creating it.  0, or -1 on error. */
    static int AppendText(String path, String data) {
        if (!path.HasValue || !data.HasValue) { errno = EINVAL; return -1; }
        FILE *fp = fopen(path, "ab");
        if (!fp) return -1;
        size_t n = strlen(data);
        int bad = n > 0 && fwrite((const char *) data, 1, n, fp) != n;
        if (fclose(fp) != 0) bad = 1;
        return bad ? -1 : 0;
    }

    /* 1 when PATH names anything (file, directory, ...), 0 otherwise. */
    static int Exists(String path) {
        if (!path.HasValue) return 0;
        struct stat st;
        return stat(path, &st) == 0;
    }

    /* 1 when PATH is a regular file (links followed). */
    static int IsFile(String path) {
        if (!path.HasValue) return 0;
        struct stat st;
        return stat(path, &st) == 0 && S_ISREG(st.st_mode);
    }

    /* 1 when PATH is a directory (links followed). */
    static int IsDir(String path) {
        if (!path.HasValue) return 0;
        struct stat st;
        return stat(path, &st) == 0 && S_ISDIR(st.st_mode);
    }

    /* Size of PATH in bytes, or -1. */
    static long SizeOf(String path) {
        if (!path.HasValue) { errno = EINVAL; return -1; }
        struct stat st;
        if (stat(path, &st) != 0) return -1;
        return (long) st.st_size;
    }

    /* Last modification of PATH in nanoseconds since the epoch, or 0 when
       it doesn't exist. */
    static long ModTime(String path) {
        if (!path.HasValue) return 0;
        struct stat st;
        if (stat(path, &st) != 0) return 0;
#if defined(__APPLE__)
        return (long) st.st_mtimespec.tv_sec * 1000000000L + (long) st.st_mtimespec.tv_nsec;
#else
        return (long) st.st_mtim.tv_sec * 1000000000L + (long) st.st_mtim.tv_nsec;
#endif
    }

    /* Delete the file PATH.  0, or -1. */
    static int RemoveFile(String path) {
        if (!path.HasValue) { errno = EINVAL; return -1; }
        return unlink(path) == 0 ? 0 : -1;
    }

    /* Rename (move) FROM to TO, replacing TO.  0, or -1. */
    static int Rename(String from, String to) {
        if (!from.HasValue || !to.HasValue) { errno = EINVAL; return -1; }
        return rename(from, to) == 0 ? 0 : -1;
    }

    /* Copy the file FROM to TO (replacing it), keeping FROM's permission
       bits.  Refuses to copy a file onto itself (EINVAL, without truncating
       it), and removes a partial TO on write/close failure.  0, or -1. */
    static int Copy(String from, String to) {
        if (!from.HasValue || !to.HasValue) { errno = EINVAL; return -1; }
        struct stat st;
        if (stat(from, &st) != 0) return -1;
        struct stat dst;
        if (stat(to, &dst) == 0 && st.st_dev == dst.st_dev && st.st_ino == dst.st_ino) {
            errno = EINVAL;
            return -1;
        }
        FILE *in = fopen(from, "rb");
        if (!in) return -1;
        FILE *out = fopen(to, "wb");
        if (!out) { int e = errno; fclose(in); errno = e; return -1; }
        char chunk[65536];
        size_t n;
        int bad = 0, saved = 0;
        while ((n = fread(chunk, 1, sizeof chunk, in)) > 0)
            if (fwrite(chunk, 1, n, out) != n) { bad = 1; saved = errno; break; }
        if (ferror(in)) { bad = 1; saved = errno; }
        fclose(in);
        if (fclose(out) != 0) { bad = 1; saved = errno; }
        if (bad) {
            unlink(to);
            errno = saved != 0 ? saved : EIO;
            return -1;
        }
        chmod(to, st.st_mode & 07777);
        return 0;
    }

    /* ---- an open file ---- */

    /* 1 when the file is open. */
    int Ok() { return Handle != null && Error == 0; }
    bool IsOpen => Handle != null && Error == 0;
    int ErrNo => Error;

    /* 1 at (or past) the end, or when not open.  Non-seekable streams
       (pipes) return feof() without disturbing the stream. */
    int Eof() {
        if (Handle == null) return 1;
        if (feof(Handle)) return 1;
        long cur = ftell(Handle);
        if (cur < 0) return 0;
        if (fseek(Handle, 0, SEEK_END) != 0) return 0;
        long end = ftell(Handle);
        if (fseek(Handle, cur, SEEK_SET) != 0) return 0;
        return end >= 0 && cur >= end;
    }

    /* Size in bytes, or -1; the position is kept.  Non-seekable streams
       return -1 without seeking. */
    long Size() {
        if (!Handle) return -1;
        long saved = ftell(Handle);
        if (saved < 0) return -1;
        if (fseek(Handle, 0, SEEK_END) != 0) return -1;
        long sz = ftell(Handle);
        if (fseek(Handle, saved, SEEK_SET) != 0) return -1;
        return sz;
    }

    /* Current byte offset, or -1. */
    long Pos() { return Handle ? ftell(Handle) : -1; }

    /* Seek: WHENCE 0 = start, 1 = current, 2 = end (SEEK_SET/CUR/END).  0, or -1. */
    int Seek(long offset, int whence) {
        if (!Handle) return -1;
        int rc = fseek(Handle, offset, whence);
        if (rc != 0) Error = errno;
        return rc;
    }

    int SeekStart(long offset) { return Seek(offset, SEEK_SET); }
    int SeekEnd(long offset) { return Seek(offset, SEEK_END); }

    /* Close now (the destructor also closes). */
    void Close() {
        if (Handle) {
            fclose(Handle);
            Handle = null;
        }
    }

    void Flush() { if (Handle) fflush(Handle); }

    /* From the current position to the end, or null on error / when not open. */
    String ReadAll() {
        if (!Handle) return null;
        FileBuf b;
        char chunk[16384];
        size_t n;
        while ((n = fread(chunk, 1, sizeof chunk, Handle)) > 0) {
            b.Reserve((long) n);
            memcpy(b.Data + b.Len, chunk, n);
            b.Len += (long) n;
            b.Data[b.Len] = 0;
        }
        if (ferror(Handle)) return null;
        return b.ToString();
    }

    /* The next line without its line end (\n or \r\n), or null at the end
       or on a read error. */
    String ReadLine() {
        if (!Handle) return null;
        FileBuf b;
        int c;
        int any = 0;
        while ((c = fgetc(Handle)) != EOF) {
            any = 1;
            if (c == '\n') break;
            b.Push((char) c);
        }
        if (ferror(Handle)) return null;
        if (!any) return null;
        if (b.Len > 0 && b.Data[b.Len - 1] == '\r') b.Data[--b.Len] = 0;
        return b.ToString();
    }

    /* Write DATA.  0, or -1. */
    int Write(String data) {
        if (!Handle || !data) return -1;
        return fputs(data, Handle) >= 0 ? 0 : -1;
    }

    /* Write DATA and a newline.  0, or -1. */
    int WriteLn(String data) {
        if (!Handle || !data) return -1;
        if (fputs(data, Handle) < 0) return -1;
        return fputc('\n', Handle) == EOF ? -1 : 0;
    }

    /* Call cb(line, line_number, ctx) for each line from the start; return
       0 from cb to stop.  LINE is a buffer that lives only during the call;
       line numbers start at 1; line ends (\n, \r\n) are removed. */
    void EachLine(int (*cb)(char *, int, void *), void *ctx) {
        if (!Handle || cb == null) return;
        if (fseek(Handle, 0, SEEK_SET) != 0) return;
        FileBuf b;
        int lineno = 0;
        int c;
        int open_line = 0;
        while ((c = fgetc(Handle)) != EOF) {
            if (c == '\n') {
                if (b.Len > 0 && b.Data[b.Len - 1] == '\r') b.Len--;
                b.Reserve(0);
                b.Data[b.Len] = 0;
                int go = cb(b.Data, ++lineno, ctx);
                b.Len = 0;
                open_line = 0;
                if (!go) return;
                continue;
            }
            b.Push((char) c);
            open_line = 1;
        }
        if (ferror(Handle)) return;
        if (open_line) {
            if (b.Len > 0 && b.Data[b.Len - 1] == '\r') b.Data[--b.Len] = 0;
            cb(b.Data, ++lineno, ctx);
        }
    }

    /* Call cb(chunk, bytes, ctx) for each CHUNK_SIZE piece from the start;
       return 0 from cb to stop.  CHUNK lives only during the call. */
    void EachChunk(int (*cb)(char *, int, void *), void *ctx, int chunk_size) {
        if (!Handle || cb == null || chunk_size <= 0) return;
        fseek(Handle, 0, SEEK_SET);
        unowned char *buf = (char *) malloc((size_t) chunk_size + 1);
        if (!buf) return;
        int got;
        while ((got = (int) fread(buf, 1, (size_t) chunk_size, Handle)) > 0) {
            buf[got] = '\0';
            if (!cb(buf, got, ctx)) break;
        }
        free(buf);
    }
};

class Path {
    /* A joined with B by one /.  An absolute B replaces A; an empty part is
       skipped. */
    static String Join(String a, String b) {
        if (a == null || a.Empty()) return b;
        if (b == null || b.Empty()) return a;
        const char *bs = b;
        if (bs[0] == '/') return b;
        const char *as = a;
        if (as[strlen(as) - 1] == '/') return a + b;
        return a + "/" + b;
    }

    /* Everything before the last /: "a/b/c" -> "a/b", "c" -> ".", "/c" -> "/". */
    static String DirName(String p) {
        const char *s = p;
        if (!s || !*s) return ".";
        int n = (int) strlen(s);
        while (n > 1 && s[n - 1] == '/') n--;     /* trailing slashes */
        int i = n - 1;
        while (i >= 0 && s[i] != '/') i--;
        if (i < 0) return ".";
        while (i > 0 && s[i - 1] == '/') i--;
        if (i == 0) return "/";
        return String.Copy(s, i);
    }

    /* The last component: "a/b/c.cy" -> "c.cy". */
    static String BaseName(String p) {
        const char *s = p;
        if (!s || !*s) return "";
        int n = (int) strlen(s);
        while (n > 1 && s[n - 1] == '/') n--;
        int i = n - 1;
        while (i >= 0 && s[i] != '/') i--;
        return String.Copy(s + i + 1, n - i - 1);
    }

    /* The extension of the last component with its dot (".cy"), or "".  A
       leading dot (".bashrc") isn't an extension. */
    static String Extension(String p) {
        String base = BaseName(p);
        const char *s = base;
        const char *dot = strrchr(s, '.');
        if (!dot || dot == s) return "";
        return String.Copy(dot, (int) strlen(dot));
    }

    /* The last component without its extension: "a/c.tar.gz" -> "c.tar". */
    static String Stem(String p) {
        String base = BaseName(p);
        const char *s = base;
        const char *dot = strrchr(s, '.');
        if (!dot || dot == s) return base;
        return String.Copy(s, (int) (dot - s));
    }

    /* P with its extension replaced by EXT (".o" or "o", or "" to remove
       it).  A missing leading dot on EXT is added automatically. */
    static String ChangeExtension(String p, String ext) {
        if (!p.HasValue) return null;
        String e = Extension(p);
        const char *s = p;
        int n = (int) strlen(s) - (int) strlen(e);
        String stem = String.Copy(s, n);
        if (!ext.HasValue || ext.Empty()) return stem;
        const char *es = ext;
        if (es[0] == '.') return stem + ext;
        return stem + "." + ext;
    }

    static bool IsAbsolute(String p) {
        const char *s = p;
        return s && s[0] == '/';
    }

    /* Remove "." parts, empty parts and resolve ".." against earlier parts
       (lexically: links aren't consulted).  Keeps a leading "/" and leading
       ".." of a relative path; "" becomes ".". */
    static String Normalize(String p) {
        const char *s = p;
        bool abs = s && s[0] == '/';
        auto parts = List<String>();
        const char *q = s ? s : "";
        while (*q) {
            while (*q == '/') q++;
            const char *e = q;
            while (*e && *e != '/') e++;
            int n = (int) (e - q);
            if (n == 0) break;
            if (n == 1 && q[0] == '.') {
                /* skip */
            } else if (n == 2 && q[0] == '.' && q[1] == '.') {
                if (parts.Count() > 0 && parts.Last() != "..") parts.RemoveAt(parts.Count() - 1);
                else if (!abs) parts.Add("..");
            } else {
                parts.Add(String.Copy(q, n));
            }
            q = e;
        }
        String joined = parts.Join("/");
        if (abs) return "/" + joined;
        if (joined.Empty()) return ".";
        return joined;
    }

    /* P made absolute against the current directory, normalized. */
    static String Absolute(String p) {
        if (IsAbsolute(p)) return Normalize(p);
        char cwd[PATH_MAX];
        if (!getcwd(cwd, sizeof cwd)) return Normalize(p);
        return Normalize(Join(cwd, p));
    }

    /* P relative to BASE (both made absolute first): Relative("/a/b/c",
       "/a/x") is "../b/c". */
    static String Relative(String p, String base) {
        String ap = Absolute(p), ab = Absolute(base);
        auto pp = ap.Split("/");
        auto bp = ab.Split("/");
        defer delete pp;
        defer delete bp;
        int i = 0;
        while (i < pp.Count() && i < bp.Count() && pp.Get(i) == bp.Get(i)) i++;
        auto out = List<String>();
        for (int k = i; k < bp.Count(); k++)
            if (!bp.Get(k).Empty()) out.Add("..");
        for (int k = i; k < pp.Count(); k++)
            if (!pp.Get(k).Empty()) out.Add(pp.Get(k));
        String r = out.Join("/");
        return r.Empty() ? "." : r;
    }

    /* Does the relative PATH match glob PATTERN?  Components are matched
       with fnmatch (*, ?, [...]); a "**" component matches any number of
       directories, including none.  * doesn't match a leading dot. */
    static bool MatchParts(List<String> *pat, int pi, List<String> *parts, int si) {
        while (pi < pat.Count()) {
            String seg = pat.Get(pi);
            if (seg == "**") {
                if (pi + 1 == pat.Count()) {
                    for (int k = si; k < parts.Count(); k++)
                        if (parts.Get(k).StartsWith(".")) return false;
                    return true;
                }
                for (int k = si; k <= parts.Count(); k++) {
                    /* ** never crosses hidden directories (matches GlobWalk);
                       an explicit ".name" pattern segment still matches one. */
                    if (k > si && parts.Get(k - 1).StartsWith(".")) break;
                    if (MatchParts(pat, pi + 1, parts, k)) return true;
                }
                return false;
            }
            if (si >= parts.Count()) return false;
            if (fnmatch(seg, parts.Get(si), FNM_PERIOD) != 0) return false;
            pi++;
            si++;
        }
        return si == parts.Count();
    }

    static bool Match(String pattern, String path) {
        if (!pattern.HasValue || !path.HasValue) return false;
        auto pat = pattern.Split("/");
        auto parts = Normalize(path).Split("/");
        defer delete pat;
        defer delete parts;
        return MatchParts(pat, 0, parts, 0);
    }

    /* Trailing `**`: collect every non-hidden entry under DIR (files and
       directories, recursively). */
    static void GlobAll(String full_dir, String rel, List<String> *out) {
        DIR *d = opendir(full_dir);
        if (!d) return;
        struct dirent *e;
        auto subdirs = List<String>();
        while ((e = readdir(d)) != null) {
            if (e->d_name[0] == '.') continue;
            String name = e->d_name;
            String sub = rel.Empty() ? name : rel + "/" + name;
            out.Add(sub);
            if (File.IsDir(Path.Join(full_dir, name))) subdirs.Add(sub);
        }
        closedir(d);
        for (String sub in subdirs) {
            String name = Path.BaseName(sub);
            GlobAll(Path.Join(full_dir, name), sub, out);
        }
    }

    /* Collect into OUT the paths under BASE/REL that match PAT from PI on.
       Hidden entries are only visited when the pattern names them. */
    static void GlobWalk(String base, String rel, List<String> *pat, int pi, List<String> *out) {
        if (pi >= pat.Count()) return;
        String seg = pat.Get(pi);
        bool last = pi + 1 == pat.Count();
        String dir = rel.Empty() ? base : Path.Join(base, rel);
        if (seg == "**") {
            if (last) {
                GlobAll(dir, rel, out);
                return;
            }
            /* zero directories ... */
            GlobWalk(base, rel, pat, pi + 1, out);
            /* ... or one more, staying on ** */
            DIR *d = opendir(dir);
            if (!d) return;
            struct dirent *e;
            auto subdirs = List<String>();
            while ((e = readdir(d)) != null) {
                if (e->d_name[0] == '.') continue;
                String name = e->d_name;
                String sub = rel.Empty() ? name : rel + "/" + name;
                if (File.IsDir(Path.Join(base, sub))) subdirs.Add(sub);
            }
            closedir(d);
            for (String sub in subdirs) GlobWalk(base, sub, pat, pi, out);
            return;
        }
        if (strpbrk(seg, "*?[") == null) {
            /* a plain name: no directory scan */
            String sub = rel.Empty() ? seg : rel + "/" + seg;
            String full = Path.Join(base, sub);
            if (last) {
                if (File.Exists(full)) out.Add(sub);
            } else if (File.IsDir(full)) {
                GlobWalk(base, sub, pat, pi + 1, out);
            }
            return;
        }
        DIR *d = opendir(dir);
        if (!d) return;
        struct dirent *e;
        auto hits = List<String>();
        while ((e = readdir(d)) != null) {
            if (strcmp(e->d_name, ".") == 0 || strcmp(e->d_name, "..") == 0) continue;
            if (fnmatch(seg, e->d_name, FNM_PERIOD) != 0) continue;
            String name = e->d_name;
            hits.Add(rel.Empty() ? name : rel + "/" + name);
        }
        closedir(d);
        for (String sub in hits) {
            if (last) out.Add(sub);
            else if (File.IsDir(Path.Join(base, sub))) GlobWalk(base, sub, pat, pi + 1, out);
        }
    }

    /* Paths under BASE matching glob PATTERN (see Match), relative to BASE,
       sorted and without duplicates.  BASE "" or "." is the current
       directory; an absolute PATTERN ignores BASE. */
    static List<String> Glob(String base, String pattern) {
        auto out = List<String>();
        if (!pattern.HasValue) return out;
        String root = (base == null || base.Empty()) ? "." : base;
        String pat = pattern;
        if (IsAbsolute(pattern)) {
            root = "/";
            pat = pattern.Substr(1, pattern.Length() - 1);
        }
        auto parts = Normalize(pat).Split("/");
        defer delete parts;
        GlobWalk(root, "", parts, 0, &out);
        out.Sort((String a, String b) => strcmp(a, b));
        auto uniq = List<String>();
        for (int i = 0; i < out.Count(); i++)
            if (i == 0 || out.Get(i) != out.Get(i - 1)) uniq.Add(out.Get(i));
        return uniq;
    }
};

class Dir {
    /* 1 when PATH is a directory. */
    static int Exists(String path) { return File.IsDir(path); }

    /* Make one directory.  0 (also when it already exists), or -1. */
    static int Create(String path) {
        if (!path.HasValue) { errno = EINVAL; return -1; }
        if (mkdir(path, 0777) == 0) return 0;
        return errno == EEXIST && File.IsDir(path) ? 0 : -1;
    }

    /* Make PATH and any missing parents (mkdir -p).  0, or -1. */
    static int CreateAll(String path) {
        if (!path.HasValue) { errno = EINVAL; return -1; }
        String p = Path.Normalize(path);
        if (File.IsDir(p)) return 0;
        String parent = Path.DirName(p);
        if (parent != p && !File.IsDir(parent) && CreateAll(parent) != 0) return -1;
        return Create(p);
    }

    /* Remove an empty directory.  0, or -1. */
    static int Remove(String path) {
        if (!path.HasValue) { errno = EINVAL; return -1; }
        return rmdir(path) == 0 ? 0 : -1;
    }

    static List<String> _entries(String path, int *ok) {
        auto out = List<String>();
        if (ok != null) *ok = 0;
        if (!path.HasValue) { errno = EINVAL; return out; }
        DIR *d = opendir(path);
        if (!d) return out;
        struct dirent *e;
        while ((e = readdir(d)) != null) {
            if (strcmp(e->d_name, ".") == 0 || strcmp(e->d_name, "..") == 0) continue;
            out.Add((String) e->d_name);
        }
        closedir(d);
        out.Sort((String a, String b) => strcmp(a, b));
        if (ok != null) *ok = 1;
        return out;
    }

    /* The names in directory PATH, sorted, without "." and ".." (empty on
       error). */
    static List<String> Entries(String path) { return _entries(path, null); }

    /* Remove PATH and everything under it (rm -r).  Symbolic links are
       removed, not followed.  A missing PATH is not an error.  Refuses "/",
       ".", ".." (and paths ending in "/." or "/..", like rm --preserve-root).
       0, or -1. */
    static int RemoveAll(String path) {
        if (!path.HasValue) { errno = EINVAL; return -1; }
        String norm = Path.Normalize(path);
        String last = Path.BaseName(path);
        if (path.Empty() || norm == "/" || last == "." || last == "..") {
            errno = EINVAL;
            return -1;
        }
        struct stat st;
        if (lstat(path, &st) != 0) return errno == ENOENT ? 0 : -1;
        if (!S_ISDIR(st.st_mode)) return unlink(path) == 0 ? 0 : -1;
        int ok = 0;
        auto names = _entries(path, &ok);
        if (!ok) return -1;
        int bad = 0;
        for (String name in names)
            if (RemoveAll(Path.Join(path, name)) != 0) bad = 1;
        if (rmdir(path) != 0) bad = 1;
        return bad ? -1 : 0;
    }

    /* The current directory, or null when it can't be determined. */
    static String Current() {
        char cwd[PATH_MAX];
        if (!getcwd(cwd, sizeof cwd)) return null;
        return (String) cwd;
    }

    /* Change the current directory.  0, or -1. */
    static int Change(String path) {
        if (!path.HasValue) { errno = EINVAL; return -1; }
        return chdir(path) == 0 ? 0 : -1;
    }
};

#endif /* FILE_H */
