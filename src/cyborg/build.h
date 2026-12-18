/* build.h — the incremental AOT build (design section 6):

     .cyborg/build/<profile>/
       mir-aot-runtime.o, mir-tls.o, runtime.stamp   once per toolchain
       <tu>.bmir, <tu>.o, <tu>.deps                  per source
       link.stamp, <name>                            the executable

   A source is rebuilt when its object is missing, when it or a header it
   includes ("..." includes, followed recursively) is newer than the
   object, or when the compiler flags or the toolchain changed (the first
   line of its .deps file). */

#ifndef CYBORG_BUILD_H
#define CYBORG_BUILD_H

#include <stdio.h>
#include <string.h>
#include "file.h"
#include "proc.h"
#include "manifest.h"
#include "toolchain.h"
#include "platform.h"

class Builder {
    Project *Proj;           /* lent */
    Toolchain *Tools;        /* lent */
    String OutDir;           /* the build directory */
    List<String> Flags;      /* classyc flags */
    List<String> SearchDirs; /* for "..." includes after the includer's dir */
    int Width;
    bool Force;
    bool Shallow;            /* the dependencies are already built */

    Builder(Project *p, Toolchain *t) {
        Proj = p;
        Tools = t;
        OutDir = p.BuildDir();
        Width = Proc.Cpus();
        Force = false;
        Shallow = false;
    }

    /* The object base name for SRC: "src/ui/main.cy" -> "src_ui_main". */
    static String UnitName(String src) {
        String s = Path.ChangeExtension(src, "");
        s = s.Replace("../", "up_");
        return s.Replace("/", "_");
    }

    /* The file named by a #include "NAME" in INCLUDER, or "" when it isn't
       found (system and missing headers aren't tracked). */
    String ResolveInclude(String includer, String name) {
        String here = Path.Join(Path.DirName(includer), name);
        if (File.IsFile(here)) return Path.Normalize(here);
        for (String d in SearchDirs) {
            String p = Path.Join(d, name);
            if (File.IsFile(p)) return Path.Normalize(p);
        }
        return "";
    }

    /* The "..." includes of FILE, without comments or conditionals: a
       header behind an #if is still a dependency, which is safe. */
    List<String> ScanIncludes(String file) {
        auto out = List<String>();
        String text = File.ReadText(file);
        if (text == null) return out;
        auto lines = text.Split("\n");
        defer delete lines;
        for (String raw in lines) {
            const char *s = raw;
            while (*s == ' ' || *s == '\t') s++;
            if (*s != '#') continue;
            s++;
            while (*s == ' ' || *s == '\t') s++;
            if (strncmp(s, "include", 7) != 0) continue;
            s += 7;
            while (*s == ' ' || *s == '\t') s++;
            if (*s != '"') continue;
            s++;
            const char *e = strchr(s, '"');
            if (!e) continue;
            String name = String.Copy(s, (int) (e - s));
            String hit = ResolveInclude(file, name);
            if (!hit.Empty()) out.Add(hit);
        }
        return out;
    }

    /* SRC and everything it includes, transitively. */
    List<String> Dependencies(String src) {
        auto seen = List<String>();
        auto todo = List<String>();
        todo.Add(Path.Normalize(src));
        while (todo.Count() > 0) {
            String f = todo.Last();
            todo.RemoveAt(todo.Count() - 1);
            bool dup = false;
            for (String s in seen)
                if (s == f) { dup = true; break; }
            if (dup) continue;
            seen.Add(f);
            auto inc = ScanIncludes(f);
            for (String i in inc) todo.Add(i);
        }
        return seen;
    }

    /* The first line of every .deps file: what the object depends on
       besides files. */
    String FlagsKey() { return "flags " + Tools.Stamp() + " " + Flags.Join(" "); }

    /* Is UNIT's object out of date? */
    bool Stale(String unit) {
        if (Force) return true;
        String obj = Path.Join(OutDir, unit + ".o");
        long built = File.ModTime(obj);
        if (built == 0) return true;
        String deps = File.ReadText(Path.Join(OutDir, unit + ".deps"));
        if (deps == null) return true;
        auto lines = deps.Split("\n");
        defer delete lines;
        if (lines.Count() < 2 || lines.Get(0) != FlagsKey()) return true;
        for (int i = 1; i < lines.Count(); i++) {
            String f = lines.Get(i);
            if (f.Empty()) continue;
            long m = File.ModTime(f);
            if (m == 0 || m > built) return true;
        }
        return false;
    }

    void WriteDeps(String unit, String src) {
        auto deps = Dependencies(src);
        String text = FlagsKey() + "\n" + deps.Join("\n") + "\n";
        File.WriteText(Path.Join(OutDir, unit + ".deps"), text);
    }

    /* The runtime objects are compiled by CC (not classyc), so their stamp
       depends on CC, the debug flag, and the runtime sources/headers — not
       on bin/classyc's mtime (rebuilding the compiler used to force a full
       ~2s gcc recompile of mir-aot-runtime.c on every build). */
    String RuntimeKey() {
        String rt = Path.Join(Tools.RuntimeDir, "mir-aot-runtime.c");
        String tls = Path.Join(Tools.MirDir, "mir-tls.c");
        String key = f"{Tools.Cc} {Proj.Debug} {File.ModTime(rt)} {File.ModTime(tls)}";
        auto hdrs = List<String>();
        hdrs.Add("cstring.h");
        hdrs.Add("cyexc.h");
        hdrs.Add("dict.h");
        hdrs.Add("cobjarena.h");
        hdrs.Add("cyfiber.h");
        hdrs.Add("cyfiber-arena.h");
        for (String h in hdrs) key += f" {File.ModTime(Path.Join(Tools.IncludeDir, h))}";
        key += f" {File.ModTime(Path.Join(Tools.MirDir, "mir.h"))}";
        return key;
    }

    bool RuntimeStale(String key) {
        if (Force) return true;
        String rto = Path.Join(OutDir, "mir-aot-runtime.o");
        String tlso = Path.Join(OutDir, "mir-tls.o");
        String old = File.ReadText(Path.Join(OutDir, "runtime.stamp"));
        return old == null || old != key || !File.IsFile(rto) || !File.IsFile(tlso);
    }

    /* The runtime build as a parallel job, so gcc compiling mir-aot-runtime.c
       overlaps with the classyc/b2obj translation units instead of blocking
       the start of every clean build. */
    Job *RuntimeJob() {
        String rt = Path.Join(Tools.RuntimeDir, "mir-aot-runtime.c");
        String tls = Path.Join(Tools.MirDir, "mir-tls.c");
        Job *j = new Job("  runtime   " + Path.BaseName(rt));
        auto cc = new List<String>();
        cc.Add(Tools.Cc);
        cc.Add("-O2");
        if (Proj.Debug) cc.Add("-g");
        cc.Add("-fno-omit-frame-pointer");
        cc.Add("-c");
        cc.Add("-I" + Tools.IncludeDir);
        cc.Add("-I" + Tools.MirDir);
        cc.Add("-I" + Tools.RuntimeDir);
        cc.Add(rt);
        cc.Add("-o");
        cc.Add(Path.Join(OutDir, "mir-aot-runtime.o"));
        j.AddQuiet(move cc);
        if (File.IsFile(tls)) {
            auto t = new List<String>();
            t.Add(Tools.Cc);
            t.Add("-O2");
            if (Proj.Debug) t.Add("-g");
            t.Add("-c");
            t.Add("-I" + Tools.MirDir);
            t.Add(tls);
            t.Add("-o");
            t.Add(Path.Join(OutDir, "mir-tls.o"));
            j.AddQuiet(move t);
        }
        return j;
    }

    /* Run the shell STEPS in the project root.  0, or the failing status. */
    int Steps(List<String> *steps, const char *what) {
        for (String s in steps) {
            fprintf(stderr, "  %-9s %s\n", what, (const char *) s);
            int rc = Proc.Shell(s, Proj.Root);
            if (rc != 0) {
                fprintf(stderr, "cyborg: %s step failed (status %d): %s\n", what, rc, (const char *) s);
                return rc;
            }
        }
        return 0;
    }

    /* Build the [deps] libraries first, each in its own build directory.
       0, or a failing status. */
    int BuildDeps() {
        auto deps = Proj.AllDeps();
        for (int i = deps.Count() - 1; i >= 0; i--) {   /* dependencies first */
            Project *d = deps.Get(i);
            fprintf(stderr, "cyborg: building %s (%s, dependency)\n", (const char *) d.Name, (const char *) d.Profile);
            Builder b = Builder(d, Tools);
            b.Width = Width;
            b.Force = Force;
            b.Shallow = true;
            int rc = b.Build("");
            if (rc != 0) return rc;
        }
        return 0;
    }

    /* The link (or archive) command for OUT from OBJECTS. */
    List<String> LinkCommand(String out, List<String> *objects) {
        auto link = List<String>();
        if (Proj.IsLib() && !Proj.IsShared()) {
            /* objects only: whoever links the archive brings the runtime
               and the libraries (LinkFlags carries them over) */
            link.Add(Tools.Ar);
            link.Add("rcs");
            link.Add(out);
            for (String o in objects) link.Add(o);
            return link;
        }
        Platform *plat = Proj.Plat;
        link.Add(Tools.Cc);
        link.Add("-o");
        link.Add(out);
        if (Proj.Debug) link.Add("-g");
        if (Proj.IsShared()) {
            /* no runtime inside: the executable that loads it provides one
               (it exports its symbols), so there is one string arena and
               one exception state.  The platform's shared_flags make the
               library's own symbols bind locally, which b2obj's PC-relative
               references need (-Bsymbolic on ELF). */
            auto sf = plat.SharedFlags(Proj.LibFileName());
            for (String f in sf) link.Add(f);
            for (String o in objects) link.Add(o);
            auto lf = Proj.LinkFlags();
            for (String f in lf) link.Add(f);
            return link;
        }
        auto ef = plat.Strings("link", "exe_flags");
        for (String f in ef) link.Add(f);
        for (String o in objects) link.Add(o);
        /* shared dependencies are copied next to the executable, which
           finds them through an rpath relative to itself */
        String here = Path.DirName(out);
        bool shared_dep = false;
        auto deps = Proj.AllDeps();
        for (Project *d in deps) {
            if (d.IsShared()) {
                link.Add(Path.Join(here, d.LibFileName()));
                shared_dep = true;
            } else {
                link.Add(d.OutputPath());
            }
        }
        if (shared_dep) {
            String rp = plat.Rpath(plat.Str("link", "origin", ""));
            if (!rp.Empty()) link.Add(rp);
        }
        link.Add(Path.Join(OutDir, "mir-aot-runtime.o"));
        String tlso = Path.Join(OutDir, "mir-tls.o");
        if (File.IsFile(tlso)) link.Add(tlso);
        auto lf = Proj.LinkFlags();
        for (String f in lf) link.Add(f);
        auto sys = plat.Strings("link", "system_libs");
        for (String name in sys) {
            auto args = plat.SystemLibArgs(name);
            for (String a in args) Project.AddArg(&link, a);
        }
        return link;
    }

    /* Copy each shared dependency next to OUT when it's missing there or
       older.  0, or 1 after a message. */
    int CopySharedDeps(String out) {
        String here = Path.DirName(out);
        auto deps = Proj.AllDeps();
        for (Project *d in deps) {
            if (!d.IsShared()) continue;
            String from = d.OutputPath();
            String to = Path.Join(here, d.LibFileName());
            if (from == to) continue;
            if (File.ModTime(to) >= File.ModTime(from) && File.SizeOf(to) == File.SizeOf(from)) continue;
            if (File.Copy(from, to) != 0) {
                fprintf(stderr, "cyborg: can't copy %s to %s\n", (const char *) from, (const char *) to);
                return 1;
            }
        }
        return 0;
    }

    /* After a failed link: the libraries that weren't found, and what to
       install. */
    void ExplainLinkFailure() {
        auto missing = Proj.LibProblems("missing");
        for (String m in missing) fprintf(stderr, "cyborg: library %s\n", (const char *) m);
        if (missing.Count() > 0) fprintf(stderr, "cyborg: `cyborg info` shows where each library was found\n");
    }

    /* Build OUTPUT ("" for the default).  0, or a failing status. */
    int Build(String output) {
        if (!Shallow) {
            int drc = BuildDeps();
            if (drc != 0) return drc;
        }
        if (Dir.CreateAll(OutDir) != 0) {
            fprintf(stderr, "cyborg: can't create %s\n", (const char *) OutDir);
            return 1;
        }
        Flags = Proj.CompilerFlags();
        SearchDirs.Clear();
        for (String inc in Proj.Includes) SearchDirs.Add(Path.Join(Proj.Root, inc));
        auto sdeps = Proj.AllDeps();
        for (Project *d in sdeps) {
            for (String inc in d.Includes) SearchDirs.Add(Path.Join(d.Root, inc));
            SearchDirs.Add(d.Root);
        }
        SearchDirs.Add(Tools.IncludeDir);

        int rc = Steps(&Proj.PreBuild, "pre");
        if (rc != 0) return rc;

        /* compile the runtime (if stale) and changed units, in parallel */
        auto jobs = List<owned Job*>();
        auto units = List<String>();
        auto rebuilt = List<String>();
        auto objects = List<String>();
        int rt_offset = 0;
        String rt_key = "";
        if (!Proj.IsLib()) {
            String rt = Path.Join(Tools.RuntimeDir, "mir-aot-runtime.c");
            if (!File.IsFile(rt)) {
                fprintf(stderr, "cyborg: no AOT runtime at %s\n", (const char *) rt);
                return 1;
            }
            rt_key = RuntimeKey();
            if (RuntimeStale(rt_key)) {
                jobs.Add(move RuntimeJob());
                rt_offset = 1;
            }
        }
        for (String src in Proj.Sources) {
            String unit = UnitName(src);
            for (String u in units)
                if (u == unit) unit = unit + "_" + f"{units.Count()}";
            units.Add(unit);
            String abs = Path.Join(Proj.Root, src);
            String bmir = Path.Join(OutDir, unit + ".bmir");
            String obj = Path.Join(OutDir, unit + ".o");
            objects.Add(obj);
            if (!Stale(unit)) continue;
            rebuilt.Add(src);
            Job *j = new Job("  compile   " + src);
            auto c = new List<String>();
            c.Add(Tools.Classyc);
            for (String fl in Flags) c.Add(fl);
            c.Add("-c");
            c.Add("-o");
            c.Add(bmir);
            c.Add(abs);
            j.Add(move c);
            auto b = new List<String>();
            b.Add(Tools.B2obj);
            b.Add(f"-O{Proj.Opt < 1 ? 1 : Proj.Opt}");
            b.Add(bmir);
            b.Add(obj);
            j.AddQuiet(move b);
            jobs.Add(move j);
        }
        if (jobs.Count() > 0) {
            rc = JobPool.RunAll(&jobs, Width);
            if (rc == 0 && rt_offset != 0)
                File.WriteText(Path.Join(OutDir, "runtime.stamp"), rt_key);
            /* record dependencies of the units that did build */
            for (int i = 0, k = 0; i < Proj.Sources.Count(); i++) {
                String src = Proj.Sources.Get(i);
                if (k < rebuilt.Count() && rebuilt.Get(k) == src) {
                    if (jobs.Get(k + rt_offset).Status == 0 && File.IsFile(objects.Get(i)))
                        WriteDeps(units.Get(i), Path.Join(Proj.Root, src));
                    else
                        File.RemoveFile(Path.Join(OutDir, units.Get(i) + ".deps"));
                    k++;
                }
            }
            if (rc != 0) {
                fprintf(stderr, "cyborg: build failed\n");
                return rc;
            }
        }

        /* link when an object, a dependency, the flags or the output
           changed */
        String out = output.Empty() ? Proj.OutputPath() : Path.Absolute(output);
        if (!Proj.IsLib()) {
            rc = CopySharedDeps(out);
            if (rc != 0) return rc;
        }
        auto link = LinkCommand(out, &objects);
        String key = Proc.Show(&link);
        String stampf = Path.Join(OutDir, "link.stamp");
        String old = File.ReadText(stampf);
        bool need = Force || jobs.Count() > 0 || old == null || old != key;
        long outm = File.ModTime(out);
        if (outm == 0) need = true;
        for (String o in objects)
            if (File.ModTime(o) > outm) need = true;
        auto deps = Proj.AllDeps();
        for (Project *d in deps)
            if (File.ModTime(d.OutputPath()) > outm) need = true;
        if (need) {
            fprintf(stderr, "  %-9s %s\n", Proj.IsLib() && !Proj.IsShared() ? "archive" : "link",
                    (const char *) Path.Relative(out, Proj.Root));
            fflush(stdout);
            /* ar adds to an existing archive: start over so a removed
               source's object goes too */
            if (Proj.IsLib() && !Proj.IsShared()) File.RemoveFile(out);
            rc = Proc.Run(&link);
            if (rc != 0) {
                fprintf(stderr, "cyborg: link failed\n");
                ExplainLinkFailure();
                return rc;
            }
            File.WriteText(stampf, key);
        } else {
            fprintf(stderr, "  up to date %s\n", (const char *) Path.Relative(out, Proj.Root));
        }
        return Steps(&Proj.PostBuild, "post");
    }
};

#endif
