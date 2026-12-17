/* platform.h — the platform files (platforms/*.toml, see platforms/README.md):
   how this machine finds headers and libraries and how it links, as data.

     detect      os, arch, distro (/etc/os-release), libc, triple
     choose      the file whose `match` fits best (or --platform NAME)
     merge       its `extends` chain base first, then the user's
                 platform.toml, then the project's [platform] table
     expand      ${vars} and [probe.*] values, lazily
     resolve     a library name to a file, linker arguments and what the
                 JIT should load */

#ifndef CYBORG_PLATFORM_H
#define CYBORG_PLATFORM_H

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/utsname.h>
#include "file.h"
#include "toml.h"
#include "proc.h"

class PlatformError : Exception {
    PlatformError(String msg) : base(msg) { }
    override String ToString() { return "cyborg: " + Message; }
};

/* How one library name resolves here. */
class LibInfo {
    String Name;
    /* file | versioned | static | script | system | builtin | framework |
       flags | missing */
    String Kind;
    String Found;        /* the file, when there is one */
    List<String> Link;   /* linker arguments */
    List<String> Jit;    /* classyc arguments for a JIT run */
    String Hint;         /* missing: what to install */

    LibInfo(String name) {
        Name = name;
        Kind = "missing";
        Found = "";
        Hint = "";
    }

    /* "z → /usr/lib/libz.so" and the like, for `cyborg info`. */
    String Describe() {
        if (Kind == "builtin") return Name + " (built in" + (Link.Count() > 0 ? ": " + Link.Join(" ") : (String) "") + ")";
        if (Kind == "framework") return Name + " → framework " + Link.Get(Link.Count() - 1);
        if (Kind == "flags") return Name + " → " + Link.Join(" ");
        if (Kind == "missing") return Name + " → NOT FOUND (" + Hint + ")";
        String s = Name + " → " + Found;
        if (Kind == "static") s += " (static: AOT only)";
        else if (Kind == "versioned") s += " (no lib" + Name + " link: using this file)";
        else if (Kind == "script") s += " (linker script)";
        else if (Kind == "system") s += " (system library)";
        return s;
    }
};

class Platform {
    String Name;              /* the chosen file */
    List<String> Chain;       /* it and what it extends, most specific first */
    List<String> Layers;      /* every file merged in, base first */
    List<String> SearchDirs;  /* where platform files are looked up */
    TomlValue *Doc;           /* owned: the merged settings */
    String Os;
    String Arch;
    String Machine;
    String Distro;
    List<String> DistroLike;
    String Libc;
    String Triple;
    Map<String, String> Vars; /* detected values and evaluated probes */
    List<String> Probing;     /* probes being evaluated, for a cycle */

    Platform() { Doc = TomlValue.NewTable(); }
    ~Platform() { delete Doc; }

    /* ---- detection ---- */

    static String Unquote(String s) {
        String t = s.Trim();
        if (t.Length() >= 2 && ((t.StartsWith("\"") && t.EndsWith("\"")) || (t.StartsWith("'") && t.EndsWith("'"))))
            return t.Substr(1, t.Length() - 2);
        return t;
    }

    void Detect() {
#if defined(__APPLE__)
        Os = "macos";
        Libc = "darwin";
#elif defined(_WIN32)
        Os = "windows";
        Libc = "mingw";
#elif defined(__FreeBSD__)
        Os = "freebsd";
        Libc = "bsd";
#else
        Os = "linux";
        Libc = "gnu";
#endif
        struct utsname u;
        Machine = uname(&u) == 0 ? (String) u.machine : (String) "unknown";
        Arch = Machine;
        if (Arch == "arm64") Arch = "aarch64";
        if (Arch == "amd64") Arch = "x86_64";
        Distro = "";
        if (Os == "linux") {
            String rel = File.ReadText("/etc/os-release");
            if (rel == null) rel = File.ReadText("/usr/lib/os-release");
            if (rel != null) {
                auto lines = rel.Split("\n");
                defer delete lines;
                for (String line in lines) {
                    if (line.StartsWith("ID=")) {
                        Distro = Unquote(line.Substr(3, line.Length() - 3)).Lower();
                    } else if (line.StartsWith("ID_LIKE=")) {
                        String like = Unquote(line.Substr(8, line.Length() - 8)).Lower();
                        auto parts = like.Split(" ");
                        defer delete parts;
                        for (String p in parts)
                            if (!p.Empty()) DistroLike.Add(p);
                    }
                }
            }
            auto musl = Path.Glob("/lib", "ld-musl-*");
            if (musl.Count() > 0) Libc = "musl";
        }
        if (Os == "macos") Triple = Machine + "-apple-darwin";
        else if (Os == "windows") Triple = Arch + "-w64-mingw32";
        else if (Os == "linux") Triple = Arch + "-linux-" + Libc;
        else Triple = Arch + "-" + Os;
        Vars.Set("os", Os);
        Vars.Set("arch", Arch);
        Vars.Set("machine", Machine);
        Vars.Set("distro", Distro);
        Vars.Set("distro_like", DistroLike.Join(" "));
        Vars.Set("libc", Libc);
        Vars.Set("triple", Triple);
        const char *home = getenv("HOME");
        Vars.Set("home", home ? (String) home : (String) "");
    }

    /* ---- choosing and merging ---- */

    /* $XDG_CONFIG_HOME/classyc, else ~/.config/classyc; "" without HOME. */
    static String UserDir() {
        const char *x = getenv("XDG_CONFIG_HOME");
        if (x && *x) return Path.Join((String) x, "classyc");
        const char *h = getenv("HOME");
        if (h && *h) return Path.Join((String) h, ".config/classyc");
        return "";
    }

    static bool In(List<String> *list, String s) {
        for (String x in list)
            if (x == s) return true;
        return false;
    }

    /* The strings of V (a string or an array of them), unexpanded. */
    static List<String> Raw(TomlValue *v, String what) {
        auto out = List<String>();
        if (v == null) return out;
        if (v.IsString()) {
            out.Add(v.Str);
            return out;
        }
        if (!v.IsArray()) throw new PlatformError(what + ": expected a string or an array of strings, found " + v.TypeName());
        for (int i = 0; i < v.Count(); i++) {
            TomlValue *e = v.At(i);
            if (!e.IsString()) throw new PlatformError(what + ": expected strings, found " + e.TypeName());
            out.Add(e.Str);
        }
        return out;
    }

    /* How well MATCH fits this machine: -1 when it doesn't (or there's no
       match table), else 2 per key, plus 1 when distro is the exact ID. */
    int Score(TomlValue *match, String file) {
        if (match == null) return -1;
        if (!match.IsTable()) throw new PlatformError(file + ": match must be a table");
        int score = 0;
        for (auto k, v in match.Fields) {
            auto want = Raw(v, file + ": match." + k);
            if (k == "os") {
                if (!In(&want, Os)) return -1;
            } else if (k == "arch") {
                if (!In(&want, Arch) && !In(&want, Machine)) return -1;
            } else if (k == "libc") {
                if (!In(&want, Libc)) return -1;
            } else if (k == "distro") {
                if (In(&want, Distro)) {
                    score++;
                } else {
                    bool like = false;
                    for (String d in DistroLike)
                        if (In(&want, d)) like = true;
                    if (!like) return -1;
                }
            } else {
                throw new PlatformError(file + ": unknown match key " + k + " (os, arch, distro, libc)");
            }
            score += 2;
        }
        return score;
    }

    /* The file for platform NAME, or "". */
    String FileFor(String name) {
        for (String d in SearchDirs) {
            String p = Path.Join(d, name + ".toml");
            if (File.IsFile(p)) return p;
        }
        return "";
    }

    /* The best-matching platform name; earlier search directories win a
       tie, then the name order. */
    String Choose() {
        String best = "";
        int best_score = -1;
        auto seen = List<String>();
        for (String dir in SearchDirs) {
            auto files = Path.Glob(dir, "*.toml");
            for (String f in files) {
                String name = Path.Stem(f);
                if (In(&seen, name)) continue;
                seen.Add(name);
                String path = Path.Join(dir, f);
                TomlValue *doc = Toml.ParseFile(path);
                int s = -1;
                try {
                    s = Score(doc.Get("match"), path);
                } catch (Exception e) {
                    delete doc;
                    throw;
                }
                delete doc;
                if (s > best_score) {
                    best = name;
                    best_score = s;
                }
            }
        }
        if (best.Empty()) {
            String where = SearchDirs.Join(", ");
            throw new PlatformError("no platform file matches " + Os + " " + Arch + " (" + (Distro.Empty() ? (String) "no distro" : Distro) +
                                    "); add one to " + where + " or pick one with --platform");
        }
        return best;
    }

    /* Is V a list edit: { prepend = [..], append = [..], replace = [..] }? */
    static bool ListEdit(TomlValue *v) {
        if (v == null || !v.IsTable() || v.Count() == 0) return false;
        for (auto k, x in v.Fields)
            if ((k != "prepend" && k != "append" && k != "replace") || !x.IsArray()) return false;
        return true;
    }

    static void AppendClones(TomlValue *to, TomlValue *from) {
        if (from == null) return;
        for (int i = 0; i < from.Count(); i++) to.Append(from.At(i).Clone());
    }

    /* Merge FROM over INTO: scalars and lists replace, tables merge, list
       edits change the earlier list. */
    static void Merge(TomlValue *into, TomlValue *from) {
        for (auto k, v in from.Fields) {
            TomlValue *old = into.Key(k);
            if (ListEdit(v)) {
                TomlValue *arr = TomlValue.NewArray();
                TomlValue *rep = v.Key("replace");
                AppendClones(arr, v.Key("prepend"));
                if (rep != null) AppendClones(arr, rep);
                else if (old != null && old.IsArray()) AppendClones(arr, old);
                AppendClones(arr, v.Key("append"));
                into.Put(k, move arr);
            } else if (v.IsTable() && old != null && old.IsTable()) {
                Merge(old, v);
            } else {
                into.Put(k, v.Clone());
            }
        }
    }

    /* Load platform NAME and its extends chain into Doc, base first. */
    void LoadChain(String name) {
        auto docs = List<owned TomlValue*>();
        auto paths = List<String>();
        String cur = name;
        while (!cur.Empty()) {
            if (In(&Chain, cur)) throw new PlatformError("platform files extend in a cycle: " + Chain.Join(" → ") + " → " + cur);
            String path = FileFor(cur);
            if (path.Empty())
                throw new PlatformError("no platform file " + cur + ".toml in " + SearchDirs.Join(", "));
            docs.Add(Toml.ParseFile(path));
            TomlValue *d = docs.Last();
            long fmt = d.GetInt("format", 0);
            String ext = d.GetString("extends", "");
            if (fmt != 1) throw new PlatformError(path + ": format must be 1, not " + f"{fmt}");
            Chain.Add(cur);
            paths.Add(path);
            cur = ext;
        }
        for (int i = docs.Count() - 1; i >= 0; i--) {
            Merge(Doc, docs.Get(i));
            Layers.Add(paths.Get(i));
        }
    }

    /* The platform for this machine: FORCED names one ("" to choose),
       DIRS are where the shipped files are, PROJECT is the project's
       [platform] table or null. */
    static Platform *Load(String shipped, String forced, TomlValue *project) {
        Platform *p = new Platform();
        try {
            p.Detect();
            const char *env_dir = getenv("CLASSYC_PLATFORM_DIR");
            if (env_dir && *env_dir) p.SearchDirs.Add((String) env_dir);
            String user = UserDir();
            if (!user.Empty() && File.IsDir(Path.Join(user, "platforms"))) p.SearchDirs.Add(Path.Join(user, "platforms"));
            if (File.IsDir(shipped)) p.SearchDirs.Add(shipped);
            if (p.SearchDirs.Count() == 0)
                throw new PlatformError("no platform files: " + shipped + " is missing (set CLASSYC_PLATFORM_DIR)");
            String name = forced;
            const char *env_name = getenv("CLASSYC_PLATFORM");
            if (name.Empty() && env_name && *env_name) name = (String) env_name;
            if (name.Empty()) name = p.Choose();
            p.Name = name;
            p.LoadChain(name);
            if (!user.Empty()) {
                String mine = Path.Join(user, "platform.toml");
                if (File.IsFile(mine)) {
                    TomlValue *m = Toml.ParseFile(mine);
                    Merge(p.Doc, m);
                    delete m;
                    p.Layers.Add(mine);
                }
            }
            if (project != null) {
                if (!project.IsTable()) throw new PlatformError("[platform] in the manifest must be a table");
                Merge(p.Doc, project);
                p.Layers.Add("[platform] in the manifest");
            }
        } catch (Exception e) {
            delete p;
            throw;
        }
        return p;
    }

    /* ---- values ---- */

    /* Evaluate [probe.NAME]: env, then run, then first_dir, then value. */
    String Probe(String name, TomlValue *pr) {
        if (In(&Probing, name)) throw new PlatformError("probe " + name + " refers to itself");
        Probing.Add(name);
        String val = "";
        String env = pr.GetString("env", "");
        if (!env.Empty()) {
            const char *e = getenv(env);
            if (e && *e) val = (String) e;
        }
        if (val.Empty() && pr.Key("run") != null) {
            auto argv = StringsOf(pr, "run", "probe." + name + ".run");
            if (argv.Count() > 0) {
                int rc = 0;
                String out = Proc.CaptureQ(&argv, &rc, true);
                if (rc == 0) {
                    auto lines = out.Split("\n");
                    defer delete lines;
                    if (lines.Count() > 0) val = lines.Get(0).Trim();
                }
            }
        }
        if (val.Empty()) {
            auto dirs = StringsOf(pr, "first_dir", "probe." + name + ".first_dir");
            for (String d in dirs)
                if (File.IsDir(d)) {
                    val = d;
                    break;
                }
        }
        if (val.Empty() && pr.Key("value") != null) {
            bool empty = false;
            val = Expand(pr.GetString("value", ""), &empty);
        }
        Probing.RemoveAt(Probing.Count() - 1);
        return val;
    }

    /* The value of ${NAME}. */
    String Var(String name) {
        if (name.StartsWith("env:")) {
            const char *e = getenv(name.Substr(4, name.Length() - 4));
            return e ? (String) e : (String) "";
        }
        if (Vars.ContainsKey(name)) return Vars.Get(name);
        TomlValue *probes = Doc.Key("probe");
        TomlValue *pr = probes == null ? null : probes.Key(name);
        if (pr == null || !pr.IsTable())
            throw new PlatformError("unknown variable ${" + name + "} (" + Layers.Join(", ") + ")");
        String v = Probe(name, pr);
        Vars.Set(name, v);
        return v;
    }

    /* S with every ${NAME} replaced; *EMPTY is set when one was empty. */
    String Expand(String s, bool *empty) {
        if (!s.Contains("${")) return s;
        String out = "";
        const char *p = s;
        while (true) {
            const char *d = strstr(p, "${");
            if (!d) {
                out += (String) p;
                break;
            }
            out += String.Copy(p, (int) (d - p));
            const char *e = strchr(d + 2, '}');
            if (!e) throw new PlatformError("unclosed ${ in \"" + s + "\"");
            String v = Var(String.Copy(d + 2, (int) (e - d - 2)));
            if (v.Empty()) *empty = true;
            out += v;
            p = e + 1;
        }
        return out;
    }

    /* S with ${KEY} set to VAL, before the other variables expand. */
    static String Fill(String s, String key, String val) { return s.Replace("${" + key + "}", val); }

    /* KEY of TABLE (a string or a list), expanded; an entry with an empty
       variable is dropped, and so is an empty entry. */
    List<String> StringsOf(TomlValue *table, String key, String what) {
        auto out = List<String>();
        if (table == null) return out;
        auto raw = Raw(table.Key(key), what);
        for (String r in raw) {
            bool empty = false;
            String v = Expand(r, &empty);
            if (!empty && !v.Empty()) out.Add(v);
        }
        return out;
    }

    /* [TABLE] KEY as an expanded list. */
    List<String> Strings(String table, String key) { return StringsOf(Doc.Key(table), key, table + "." + key); }

    /* [TABLE] KEY unexpanded (for ${name} and ${file} fills). */
    List<String> RawStrings(String table, String key) {
        TomlValue *t = Doc.Key(table);
        if (t == null) return List<String>();
        return Raw(t.Key(key), table + "." + key);
    }

    /* [TABLE] KEY as an expanded string, DEF when absent. */
    String Str(String table, String key, String def) {
        TomlValue *t = Doc.Key(table);
        if (t == null || t.Key(key) == null) return def;
        TomlValue *v = t.Key(key);
        if (!v.IsString()) throw new PlatformError(table + "." + key + ": expected a string, found " + v.TypeName());
        bool empty = false;
        return Expand(v.Str, &empty);
    }

    bool Bool(String table, String key, bool def) {
        TomlValue *t = Doc.Key(table);
        return t == null ? def : t.GetBool(key, def);
    }

    static List<String> Existing(List<String> *dirs) {
        auto out = List<String>();
        for (String d in dirs)
            if (File.IsDir(d) && !In(&out, d)) out.Add(d);
        return out;
    }

    /* ---- what the build uses ---- */

    List<String> HeaderDirs() {
        auto all = Strings("headers", "system");
        return Existing(&all);
    }
    List<String> FrameworkDirs() {
        auto all = Strings("headers", "frameworks");
        return Existing(&all);
    }
    List<String> LibDirs() {
        auto all = Strings("libs", "dirs");
        return Existing(&all);
    }

    String Cc() { return Str("tools", "cc", "cc"); }
    String Ar() { return Str("tools", "ar", "ar"); }
    String ExeSuffix() { return Str("link", "exe_suffix", ""); }

    /* The file name of library NAME: shared or static. */
    String LibName(String name, bool shared) {
        return Str("libs", "prefix", "lib") + name + (shared ? Str("libs", "shared", ".so") : Str("libs", "static", ".a"));
    }

    /* classyc options for the platform's headers: the built-in list is
       replaced only when the platform names some. */
    List<String> ClassycFlags() {
        auto f = List<String>();
        auto hdrs = HeaderDirs();
        if (hdrs.Count() > 0) {
            f.Add("-nostdinc");
            for (String d in hdrs) {
                f.Add("-isystem");
                f.Add(d);
            }
        }
        auto fws = FrameworkDirs();
        for (String d in fws) f.Add("-F" + d);
        return f;
    }

    /* The linker arguments for one of [link] system_libs. */
    List<String> SystemLibArgs(String name) {
        TomlValue *aliases = Doc.Key("alias");
        TomlValue *al = aliases == null ? null : aliases.Key(name);
        if (al != null && al.IsTable() && al.Key("link") != null) return StringsOf(al, "link", "alias." + name + ".link");
        auto out = List<String>();
        out.Add("-l" + name);
        return out;
    }

    /* [link] shared_flags for the library file FILE. */
    List<String> SharedFlags(String file) {
        auto out = List<String>();
        auto raw = RawStrings("link", "shared_flags");
        for (String r in raw) {
            bool empty = false;
            String v = Expand(Fill(r, "file", file), &empty);
            if (!empty && !v.Empty()) out.Add(v);
        }
        return out;
    }

    /* The rpath argument for DIR ("" when the platform has none). */
    String Rpath(String dir) {
        TomlValue *t = Doc.Key("link");
        if (t == null || t.Key("rpath") == null) return "";
        bool empty = false;
        String v = Expand(Fill(t.GetString("rpath", ""), "dir", dir), &empty);
        return empty ? (String) "" : v;
    }

    /* What to say when library NAME is missing. */
    String Hint(String name) {
        TomlValue *h = Doc.Key("hints");
        if (h == null) return "not found";
        String raw = h.GetString(name, h.GetString("*", "not found"));
        bool empty = false;
        return Expand(Fill(raw, "name", name), &empty);
    }

    /* ---- libraries ---- */

    /* -1, 0 or 1: A and B compared with digit runs as numbers. */
    static int VersionCmp(String a, String b) {
        const char *x = a;
        const char *y = b;
        while (*x && *y) {
            if (*x >= '0' && *x <= '9' && *y >= '0' && *y <= '9') {
                long m = strtol(x, (char **) &x, 10);
                long n = strtol(y, (char **) &y, 10);
                if (m != n) return m < n ? -1 : 1;
                continue;
            }
            if (*x != *y) return *x < *y ? -1 : 1;
            x++;
            y++;
        }
        return *x ? 1 : (*y ? -1 : 0);
    }

    /* Is PATH a GNU ld script (libm.so on glibc) rather than a library? */
    static bool LinkerScriptP(String path) {
        long size = File.SizeOf(path);
        if (size <= 0 || size > 65536) return false;
        String text = File.ReadText(path);
        if (text == null || text.StartsWith("\x7f" "ELF")) return false;
        return text.Contains("GROUP") || text.Contains("INPUT");
    }

    /* Add to LI.Jit the libraries the ld script at PATH names. */
    void ScriptLibs(String path, List<String> *dirs, LibInfo *li, int depth) {
        String text = File.ReadText(path);
        if (text == null) return;
        /* drop comments, then split on blanks and punctuation */
        String plain = "";
        const char *s = text;
        while (*s) {
            if (s[0] == '/' && s[1] == '*') {
                const char *e = strstr(s + 2, "*/");
                s = e ? e + 2 : s + strlen(s);
                plain += " ";
                continue;
            }
            char c = *s++;
            plain += (c == '(' || c == ')' || c == ',' || c == '\n' || c == '\t' || c == '\r') ? (String) " " : String.Copy(&c, 1);
        }
        auto words = plain.Split(" ");
        defer delete words;
        String stat = Str("libs", "static", ".a");
        for (String w in words) {
            if (w.Empty() || w == "GROUP" || w == "INPUT" || w == "AS_NEEDED") continue;
            if (w.StartsWith("-l")) {
                LibInfo *sub = Resolve(w.Substr(2, w.Length() - 2), dirs, depth + 1);
                for (String j in sub.Jit)
                    if (!In(&li.Jit, j)) li.Jit.Add(j);
                delete sub;
                continue;
            }
            if (w.EndsWith(stat)) continue;
            String p = "";
            if (Path.IsAbsolute(w)) {
                if (File.IsFile(w)) p = w;
            } else {
                for (String d in dirs) {
                    String c = Path.Join(d, w);
                    if (File.IsFile(c)) {
                        p = c;
                        break;
                    }
                }
            }
            if (p.Empty()) continue;   /* OUTPUT_FORMAT(...) words and the like */
            if (LinkerScriptP(p)) ScriptLibs(p, dirs, li, depth + 1);
            else if (!In(&li.Jit, "-l" + p)) li.Jit.Add("-l" + p);
        }
    }

    /* LI found as the shared library PATH in DIR. */
    void FoundShared(LibInfo *li, String path, String dir, List<String> *dirs, int depth) {
        li.Found = path;
        li.Link.Add("-L" + dir);
        li.Link.Add("-l" + li.Name);
        if (LinkerScriptP(path)) {
            li.Kind = "script";
            ScriptLibs(path, dirs, li, depth);
        } else {
            li.Kind = "file";
            li.Jit.Add("-l" + path);
        }
    }

    /* Library NAME: an alias, a path, or a search of EXTRA then the
       platform's directories.  The caller owns the result. */
    LibInfo *Resolve(String name, List<String> *extra, int depth) {
        LibInfo *li = new LibInfo(name);
        if (depth > 8) {
            li.Hint = "libraries refer to each other too deeply";
            li.Link.Add("-l" + name);
            return li;
        }
        TomlValue *aliases = Doc.Key("alias");
        TomlValue *al = aliases == null ? null : aliases.Key(name);
        if (al != null) {
            if (!al.IsTable()) {
                delete li;
                throw new PlatformError("alias." + name + " must be a table");
            }
            String fw = al.GetString("framework", "");
            String target = al.GetString("lib", "");
            if (!fw.Empty()) {
                li.Kind = "framework";
                li.Link.Add("-framework");
                li.Link.Add(fw);
                li.Jit.Add("-framework");
                li.Jit.Add(fw);
                return li;
            }
            if (!target.Empty() && target != name) {
                delete li;
                LibInfo *r = Resolve(target, extra, depth + 1);
                r.Name = name;
                return r;
            }
            bool has_link = al.Key("link") != null;
            if (has_link) li.Link = StringsOf(al, "link", "alias." + name + ".link");
            if (al.GetString("jit", "") == "builtin") {
                li.Kind = "builtin";
                if (!has_link) li.Link.Add("-l" + name);
                return li;
            }
            if (has_link) {
                li.Kind = "flags";
                return li;
            }
        }
        String stat = Str("libs", "static", ".a");
        if (name.Contains("/")) {
            li.Found = name;
            li.Link.Add(name);
            if (!File.IsFile(name)) {
                li.Kind = "missing";
                li.Hint = "no such file";
            } else if (name.EndsWith(stat)) {
                li.Kind = "static";
            } else {
                li.Kind = "file";
                li.Jit.Add("-l" + name);
            }
            return li;
        }
        auto dirs = List<String>();
        for (String d in extra)
            if (!In(&dirs, d)) dirs.Add(d);
        auto plat = LibDirs();
        for (String d in plat)
            if (!In(&dirs, d)) dirs.Add(d);
        String shared = LibName(name, true);
        String sfile = LibName(name, false);
        /* like the linker: the first directory with either file */
        for (String d in dirs) {
            String p = Path.Join(d, shared);
            if (File.IsFile(p)) {
                FoundShared(li, p, d, &dirs, depth);
                return li;
            }
            String q = Path.Join(d, sfile);
            if (File.IsFile(q)) {
                li.Kind = "static";
                li.Found = q;
                li.Link.Add("-L" + d);
                li.Link.Add("-l" + name);
                return li;
            }
        }
        /* only a versioned file (no -dev symlink): use it by path */
        auto pats = RawStrings("libs", "versioned");
        for (String d in dirs) {
            String best = "";
            for (String pat in pats) {
                bool empty = false;
                String g = Expand(Fill(pat, "name", name), &empty);
                if (empty) continue;
                auto hits = Path.Glob(d, g);
                for (String h in hits)
                    if (best.Empty() || VersionCmp(h, best) > 0) best = h;
            }
            if (!best.Empty()) {
                String p = Path.Join(d, best);
                li.Kind = "versioned";
                li.Found = p;
                li.Link.Add(p);
                li.Jit.Add("-l" + p);
                return li;
            }
        }
        /* a system library known only by its stub (macOS .tbd) */
        TomlValue *libs = Doc.Key("libs");
        TomlValue *stubs = libs == null ? null : libs.Key("stubs");
        if (stubs != null && stubs.IsTable()) {
            auto sdirs = StringsOf(stubs, "dirs", "libs.stubs.dirs");
            String suffix = stubs.GetString("suffix", ".tbd");
            for (String d in sdirs) {
                String p = Path.Join(d, Str("libs", "prefix", "lib") + name + suffix);
                if (File.IsFile(p)) {
                    li.Kind = "system";
                    li.Found = p;
                    li.Link.Add("-l" + name);
                    li.Jit.Add("-l" + name);
                    return li;
                }
            }
        }
        /* last resort: ask the C compiler where its linker would look */
        if (Bool("libs", "ask_cc", false)) {
            auto argv = List<String>();
            argv.Add(Cc());
            argv.Add("-print-file-name=" + shared);
            int rc = 0;
            String out = Proc.CaptureQ(&argv, &rc, true).Trim();
            if (rc == 0 && out != shared && Path.IsAbsolute(out) && File.IsFile(out)) {
                String p = Path.Normalize(out);
                FoundShared(li, p, Path.DirName(p), &dirs, depth);
                return li;
            }
        }
        li.Kind = "missing";
        li.Link.Add("-l" + name);
        li.Jit.Add("-l" + name);   /* classyc still asks the loader */
        li.Hint = Hint(name);
        return li;
    }
};

#endif
