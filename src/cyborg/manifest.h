/* manifest.h — the cyproj manifest: discovery, defaults, profiles and the
   resolved source list (newdocs/cyborg-design.md sections 2 and 3). */

#ifndef CYBORG_MANIFEST_H
#define CYBORG_MANIFEST_H

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "file.h"
#include "toml.h"
#include "proc.h"
#include "platform.h"

class ProjectError : Exception {
    ProjectError(String msg) : base(msg) { }
    override String ToString() { return "cyborg: " + Message; }
};

class Project {
    String Root;              /* directory holding the manifest */
    String ManifestPath;      /* "" in single-file mode */
    TomlValue *Doc;           /* owned; an empty table in single-file mode */
    String Name;
    String Version;
    String Kind;              /* exe | lib | test */
    String LibType;           /* lib: static | shared */
    String Profile;           /* debug | release | ... */

    /* resolved settings for Profile */
    int Opt;
    bool Debug;
    bool Exceptions;
    bool ObjectGuards;
    bool AutoRelease;
    bool SafetyErrors;
    bool WarnCopy;
    List<String> Sources;     /* relative to Root */
    List<String> Includes;
    List<String> Defines;
    List<String> CompilerExtra;
    List<String> Libs;
    List<String> LibDirs;
    List<String> Frameworks;
    List<String> PkgConfig;
    List<String> LinkExtra;
    List<String> PreBuild;
    List<String> PostBuild;
    List<owned Project*> Deps; /* [deps], loaded with the same profile */
    Platform *Plat;           /* lent: set by UsePlatform after loading */

    Project() {
        Doc = null;
        Plat = null;
        Opt = 0;
        Debug = false;
        Exceptions = true;
        ObjectGuards = false;
        AutoRelease = false;
        SafetyErrors = false;
        WarnCopy = false;
    }
    ~Project() { delete Doc; }

    /* The manifest in DIR: cyproj.toml, else the only *.cyproj; "" if none. */
    static String ManifestIn(String dir) {
        String p = Path.Join(dir, "cyproj.toml");
        if (File.IsFile(p)) return p;
        auto hits = Path.Glob(dir, "*.cyproj");
        if (hits.Count() == 1) return Path.Join(dir, hits[0]);
        if (hits.Count() > 1)
            throw new ProjectError(f"{dir} has {hits.Count()} *.cyproj files; name one with -p");
        return "";
    }

    /* Search START and its parents, stopping after a git root. */
    static String Find(String start) {
        String dir = Path.Absolute(start);
        while (true) {
            String m = ManifestIn(dir);
            if (!m.Empty()) return m;
            if (File.Exists(Path.Join(dir, ".git"))) return "";
            String up = Path.DirName(dir);
            if (up == dir) return "";
            dir = up;
        }
    }

    /* Strings from KEY in TABLE (a string or an array of strings) added to
       OUT. */
    static void AddStrings(TomlValue *table, String key, List<String> *out) {
        if (table == null) return;
        TomlValue *v = table.Key(key);
        if (v == null) return;
        if (v.IsString()) { out.Add(v.Str); return; }
        if (!v.IsArray()) throw new ProjectError(f"{key}: expected a string or an array of strings, found {v.TypeName()}");
        for (int i = 0; i < v.Count(); i++) {
            TomlValue *e = v.At(i);
            if (!e.IsString()) throw new ProjectError(f"{key}[{i}]: expected a string, found {e.TypeName()}");
            out.Add(e.Str);
        }
    }

    /* Apply compiler settings from TABLE ([compiler] or a [profile.*]). */
    void ApplyCompiler(TomlValue *t) {
        if (t == null) return;
        Opt = (int) t.GetInt("opt", Opt);
        Debug = t.GetBool("debug", Debug);
        Exceptions = t.GetBool("exceptions", Exceptions);
        ObjectGuards = t.GetBool("object_guards", ObjectGuards);
        AutoRelease = t.GetBool("auto_release", AutoRelease);
        SafetyErrors = t.GetBool("safety_errors", SafetyErrors);
        WarnCopy = t.GetBool("warn_copy", WarnCopy);
        AddStrings(t, "extra_flags", &CompilerExtra);
        if (Opt < 0 || Opt > 3) throw new ProjectError(f"opt must be 0..3, not {Opt}");
    }

    void ApplyLink(TomlValue *t) {
        if (t == null) return;
        AddStrings(t, "libs", &Libs);
        AddStrings(t, "lib_dirs", &LibDirs);
        AddStrings(t, "frameworks", &Frameworks);
        AddStrings(t, "pkg_config", &PkgConfig);
        AddStrings(t, "extra_flags", &LinkExtra);
    }

    /* The project's sources: `sources` minus `exclude`, else src/**\/*.cy,
       else main.cy, else *.cy at the root. */
    void ResolveSources() {
        auto patterns = List<String>();
        auto excludes = List<String>();
        AddStrings(Doc, "sources", &patterns);
        AddStrings(Doc, "exclude", &excludes);
        if (patterns.Count() == 0) {
            if (File.IsDir(Path.Join(Root, "src"))) patterns.Add("src/**/*.cy");
            else if (File.IsFile(Path.Join(Root, "main.cy"))) patterns.Add("main.cy");
            else patterns.Add("*.cy");
        }
        for (String pat in patterns) {
            auto hits = Path.Glob(Root, pat);
            if (hits.Count() == 0 && strpbrk(pat, "*?[") == null)
                throw new ProjectError(f"source {pat} not found");
            for (String h in hits) {
                bool skip = false;
                for (String ex in excludes)
                    if (Path.Match(ex, h)) { skip = true; break; }
                if (skip) continue;
                bool dup = false;
                for (String s in Sources)
                    if (s == h) { dup = true; break; }
                if (!dup) Sources.Add(h);
            }
        }
        if (Sources.Count() == 0) throw new ProjectError("no sources (set `sources` in the manifest)");
    }

    /* The OS name used by [link.<os>]. */
    static String OsName() {
#if defined(__APPLE__)
        return "macos";
#elif defined(_WIN32)
        return "windows";
#else
        return "linux";
#endif
    }

    /* Resolve everything for PROFILE ("debug", "release", ...). */
    void Resolve(String profile) {
        Profile = profile;
        Name = Doc.GetString("name", "");
        if (Name.Empty()) Name = Path.BaseName(Root);
        Version = Doc.GetString("version", "0.0.0");
        Kind = Doc.GetString("kind", "exe");
        if (Kind != "exe" && Kind != "lib" && Kind != "test")
            throw new ProjectError(f"kind must be exe, lib or test, not \"{Kind}\"");
        LibType = Doc.GetString("lib_type", "static");
        if (LibType != "static" && LibType != "shared")
            throw new ProjectError(f"lib_type must be static or shared, not \"{LibType}\"");
        /* built-in profile defaults, then [compiler], then [profile.NAME] */
        if (profile == "release") { Opt = 3; Debug = false; }
        else { Opt = 0; Debug = true; }
        ApplyCompiler(Doc.Get("compiler"));
        TomlValue *prof = null;
        TomlValue *profiles = Doc.Get("profile");
        if (profiles != null) prof = profiles.Key(profile);
        if (prof == null && profile != "debug" && profile != "release")
            throw new ProjectError(f"no [profile.{profile}] in {ManifestPath}");
        ApplyCompiler(prof);
        AddStrings(Doc, "includes", &Includes);
        AddStrings(Doc, "defines", &Defines);
        if (prof != null) AddStrings(prof, "defines", &Defines);
        TomlValue *link = Doc.Get("link");
        ApplyLink(link);
        if (link != null) ApplyLink(link.Key(OsName()));
        TomlValue *steps = Doc.Get("steps");
        AddStrings(steps, "pre_build", &PreBuild);
        AddStrings(steps, "post_build", &PostBuild);
        ResolveSources();
    }

    /* The manifest a [deps] entry names: PATH (relative to the dependent's
       ROOT) is a manifest file or a directory holding one. */
    static String DepManifest(String root, String name, String path) {
        String full = Path.Normalize(Path.Join(root, path));
        if (File.IsFile(full)) return full;
        if (!File.IsDir(full)) throw new ProjectError(f"dependency {name}: no such directory {full}");
        String m = ManifestIn(full);
        if (m.Empty()) throw new ProjectError(f"dependency {name}: no cyproj.toml or *.cyproj in {full}");
        return m;
    }

    /* Load the manifest at PATH and, recursively, its [deps].  STACK holds
       the manifests being loaded, to report a cycle. */
    static Project *LoadAt(String path, String profile, List<String> *stack) {
        String abs = Path.Absolute(path);
        for (String s in stack)
            if (s == abs) throw new ProjectError("dependency cycle: " + stack.Join(" -> ") + " -> " + abs);
        Project *p = new Project();
        try {
            p.ManifestPath = path;
            p.Root = Path.DirName(abs);
            p.Doc = Toml.ParseFile(path);
            p.Resolve(profile);
            TomlValue *deps = p.Doc.Get("deps");
            if (deps != null) {
                if (!deps.IsTable()) throw new ProjectError("[deps] must be a table");
                stack.Add(abs);
                for (auto name, spec in deps.Fields) {
                    String dpath = "";
                    if (spec.IsString()) dpath = spec.Str;
                    else if (spec.IsTable()) dpath = spec.GetString("path", "");
                    if (dpath.Empty())
                        throw new ProjectError("dependency " + name + ": give a path, as " + name + " = { path = \"../" + name + "\" }");
                    Project *d = LoadAt(DepManifest(p.Root, name, dpath), profile, stack);
                    if (d.Kind != "lib") {
                        String k = d.Kind;
                        delete d;
                        throw new ProjectError("dependency " + name + " is kind \"" + k + "\"; only a lib can be a dependency");
                    }
                    p.Deps.Add(move d);
                }
                stack.RemoveAt(stack.Count() - 1);
            }
        } catch (Exception e) {
            delete p;
            throw;
        }
        return p;
    }

    /* Load the manifest at PATH with its dependencies. */
    static Project *Load(String path, String profile) {
        auto stack = List<String>();
        return LoadAt(path, profile, &stack);
    }

    /* Every dependency, direct or not, once each, dependents before their
       dependencies (the order a static link needs). */
    void PostOrder(List<Project*> *out) {
        for (Project *d in Deps) {
            bool seen = false;
            for (Project *o in out)
                if (o.Root == d.Root) { seen = true; break; }
            if (seen) continue;
            d.PostOrder(out);
            out.Add(d);
        }
    }
    List<Project*> AllDeps() {
        auto post = List<Project*>();
        PostOrder(&post);
        auto out = List<Project*>();
        for (int i = post.Count() - 1; i >= 0; i--) out.Add(post.Get(i));
        return out;
    }

    /* A project for one source file with no manifest (`cyborg run x.cy`).
       Leading `//#link NAME` and `//#pkg-config NAME` lines add libraries. */
    static Project *Single(String file, String profile) {
        String abs = Path.Absolute(file);
        String text = File.ReadText(abs);
        if (text == null) throw new ProjectError(f"can't read {file}");
        Project *p = new Project();
        try {
            p.ManifestPath = "";
            p.Root = Path.DirName(abs);
            p.Doc = TomlValue.NewTable();
            p.Doc.Put("name", TomlValue.NewString(Path.Stem(abs)));
            auto src = TomlValue.NewArray();
            src.Append(TomlValue.NewString(Path.BaseName(abs)));
            p.Doc.Put("sources", move src);
            p.Resolve(profile);
            auto lines = text.Split("\n");
            defer delete lines;
            for (String line in lines) {
                if (line.StartsWith("//#link ")) p.Libs.Add(line.Substr(8, line.Length() - 8).Trim());
                else if (line.StartsWith("//#pkg-config ")) p.PkgConfig.Add(line.Substr(14, line.Length() - 14).Trim());
                else if (!line.Trim().Empty() && !line.StartsWith("//")) break;
            }
        } catch (Exception e) {
            delete p;
            throw;
        }
        return p;
    }

    /* pkg-config --cflags (FLAG "cflags") or --libs for every package,
       split into words. */
    List<String> PkgFlags(String which) {
        auto out = List<String>();
        if (PkgConfig.Count() == 0) return out;
        auto argv = List<String>();
        argv.Add("pkg-config");
        argv.Add("--" + which);
        for (String pkg in PkgConfig) argv.Add(pkg);
        int rc = 0;
        String text = Proc.Capture(&argv, &rc);
        if (rc != 0) throw new ProjectError("pkg-config --" + which + " " + PkgConfig.Join(" ") + " failed");
        auto words = text.Trim().Split(" ");
        defer delete words;
        for (String w in words)
            if (!w.Trim().Empty()) out.Add(w.Trim());
        return out;
    }

    /* classyc options shared by JIT and AOT: optimization, debug info,
       feature flags, include directories and defines. */
    List<String> CompilerFlags() {
        auto f = List<String>();
        f.Add(f"-O{Opt}");
        if (Debug) f.Add("-g");
        if (!Exceptions) f.Add("-fno-exceptions");
        if (ObjectGuards) f.Add("-fobject-guards");
        if (AutoRelease) f.Add("-fauto-release");
        if (SafetyErrors) f.Add("-fsafety-errors");
        if (WarnCopy) f.Add("-Wcopy");
        for (String inc in Includes) f.Add("-I" + Path.Join(Root, inc));
        /* a dependency's include directories, and its root */
        auto deps = AllDeps();
        for (Project *d in deps) {
            for (String inc in d.Includes) f.Add("-I" + Path.Join(d.Root, inc));
            f.Add("-I" + d.Root);
        }
        for (String d in Defines) f.Add("-D" + d);
        auto pc = PkgFlags("cflags");
        for (int i = 0; i < pc.Count(); i++) {
            String w = pc.Get(i);
            if (w.StartsWith("-I") || w.StartsWith("-D")) {
                f.Add(w);
            } else if (w == "-isystem" && i + 1 < pc.Count()) {
                f.Add(w);
                f.Add(pc.Get(++i));
            } else if (w.StartsWith("-isystem")) {
                f.Add(w);
            }
        }
        if (Plat != null) {
            auto pf = Plat.ClassycFlags();
            for (String w in pf) f.Add(w);
        }
        for (String x in CompilerExtra) f.Add(x);
        return f;
    }

    /* This project and its dependencies use PLAT. */
    void UsePlatform(Platform *plat) {
        Plat = plat;
        for (Project *d in Deps) d.UsePlatform(plat);
    }

    /* Where the project says libraries are: lib_dirs and pkg-config -L. */
    List<String> LibSearchDirs() {
        auto out = List<String>();
        for (String d in LibDirs) out.Add(Path.IsAbsolute(d) ? d : Path.Join(Root, d));
        auto pc = PkgFlags("libs");
        for (String w in pc)
            if (w.StartsWith("-L") && w.Length() > 2) out.Add(w.Substr(2, w.Length() - 2));
        return out;
    }

    /* Each of `libs`, resolved for the platform. */
    List<owned LibInfo*> ResolveLibs() {
        auto out = List<owned LibInfo*>();
        if (Plat == null) return out;
        auto dirs = LibSearchDirs();
        for (String l in Libs) {
            String name = l;
            if (l.Contains("/") && !Path.IsAbsolute(l)) name = Path.Join(Root, l);
            LibInfo *li = Plat.Resolve(name, &dirs, 0);
            out.Add(move li);
        }
        return out;
    }

    /* Add A to F, once if it's -l or -L. */
    static void AddArg(List<String> *f, String a) {
        if (a.StartsWith("-l") || a.StartsWith("-L"))
            for (String have in f)
                if (have == a) return;
        f.Add(a);
    }

    /* classyc options that load the libraries in a JIT run, this project's
       and its dependencies'. */
    List<String> JitFlags() {
        auto f = List<String>();
        auto libs = ResolveLibs();
        for (LibInfo *li in libs)
            for (String a in li.Jit) AddArg(&f, a);
        for (String fw in Frameworks) {
            f.Add("-framework");
            f.Add(fw);
        }
        auto pc = PkgFlags("libs");
        auto dirs = LibSearchDirs();
        for (int i = 0; i < pc.Count(); i++) {
            String w = pc.Get(i);
            if (w.StartsWith("-l") && w.Length() > 2 && Plat != null) {
                LibInfo *li = Plat.Resolve(w.Substr(2, w.Length() - 2), &dirs, 0);
                for (String a in li.Jit) AddArg(&f, a);
                delete li;
            } else if (w == "-framework" && i + 1 < pc.Count()) {
                f.Add(w);
                f.Add(pc.Get(++i));
            }
        }
        for (Project *d in Deps) {
            auto df = d.JitFlags();
            for (String a in df) AddArg(&f, a);
        }
        return f;
    }

    /* "name: hint" for each library that wasn't found (KIND "missing"),
       or that is static only ("static"), here and in the dependencies. */
    List<String> LibProblems(String kind) {
        auto out = List<String>();
        auto libs = ResolveLibs();
        for (LibInfo *li in libs)
            if (li.Kind == kind) {
                String line = kind == "missing" ? li.Name + ": " + li.Hint : li.Name + " (" + li.Found + ")";
                bool dup = false;
                for (String have in out)
                    if (have == line) dup = true;
                if (!dup) out.Add(line);
            }
        for (Project *d in Deps) {
            auto dp = d.LibProblems(kind);
            for (String line in dp) {
                bool dup = false;
                for (String have in out)
                    if (have == line) dup = true;
                if (!dup) out.Add(line);
            }
        }
        return out;
    }

    /* Linker options: library directories, libraries, frameworks,
       pkg-config --libs and extra flags. */
    List<String> LinkFlags() {
        auto f = List<String>();
        for (String d in LibDirs) AddArg(&f, "-L" + (Path.IsAbsolute(d) ? d : Path.Join(Root, d)));
        if (Plat != null) {
            auto libs = ResolveLibs();
            for (LibInfo *li in libs)
                for (String a in li.Link) AddArg(&f, a);
        } else {
            for (String l in Libs) AddArg(&f, "-l" + l);
        }
        for (String fw in Frameworks) {
            f.Add("-framework");
            f.Add(fw);
        }
        auto pc = PkgFlags("libs");
        for (String w in pc) AddArg(&f, w);
        for (String x in LinkExtra) f.Add(x);
        /* what the dependencies link against (a static archive doesn't
           carry it) */
        for (Project *d in Deps) {
            auto df = d.LinkFlags();
            for (String w in df) AddArg(&f, w);
        }
        return f;
    }

    /* .cyborg/build/<profile> under the root. */
    String BuildDir() { return Path.Join(Root, ".cyborg/build/" + Profile); }

    bool IsLib() { return Kind == "lib"; }
    bool IsShared() { return Kind == "lib" && LibType == "shared"; }

    /* The library's file name: libNAME.a, libNAME.so or libNAME.dylib. */
    String LibFileName() {
        if (Plat != null) return Plat.LibName(Name, IsShared());
        if (!IsShared()) return "lib" + Name + ".a";
#if defined(__APPLE__)
        return "lib" + Name + ".dylib";
#else
        return "lib" + Name + ".so";
#endif
    }

    /* Where `build` puts the executable or library. */
    String OutputPath() {
        if (IsLib()) return Path.Join(BuildDir(), LibFileName());
        return Path.Join(BuildDir(), Name + (Plat != null ? Plat.ExeSuffix() : (String) ""));
    }
};

#endif
