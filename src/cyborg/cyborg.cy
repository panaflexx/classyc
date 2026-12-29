/* cyborg — ClassyC's project runner and build tool (newdocs/cyborg-design.md).

     cyborg init [name]                 scaffold cyproj.toml and src/main.cy
     cyborg run [opts] [file.cy] [-- args]   run with the JIT (--aot: build, then run)
     cyborg build [opts] [-o path]      incremental AOT build
     cyborg info [opts]                 the resolved project
     cyborg clean [--all]               remove build/ (--all: also .cyborg/)
     cyborg platform [--flags]          the platform files chosen and their values

   opts: --release, --profile NAME, -p MANIFEST, -v/--verbose, -j N, --force,
         --platform NAME */

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <errno.h>
#include "file.h"
#include "toml.h"
#include "proc.h"
#include "toolchain.h"
#include "platform.h"
#include "manifest.h"
#include "build.h"

#define CYBORG_VERSION "0.1.0"

class Options {
    String Command;
    String Profile;
    String Manifest;      /* -p */
    String Output;        /* -o */
    String File;          /* single-file mode */
    String Name;          /* init */
    String Platform;      /* --platform */
    bool Aot;
    bool Flags;           /* platform --flags */
    bool All;
    bool Force;
    int Jobs;
    List<String> ProgramArgs;

    Options() {
        Command = "";
        Profile = "debug";
        Manifest = "";
        Output = "";
        File = "";
        Name = "";
        Platform = "";
        Aot = false;
        Flags = false;
        All = false;
        Force = false;
        Jobs = 0;
    }
};

void usage(FILE *to) {
    fprintf(to,
        "cyborg " CYBORG_VERSION " — ClassyC project runner and build tool\n"
        "\n"
        "usage: cyborg <command> [options]\n"
        "\n"
        "  init [name]                  make cyproj.toml and src/main.cy here\n"
        "  run [file.cy] [-- args...]   run with the JIT (a file: no manifest needed)\n"
        "      --aot                    build a native binary, then run it\n"
        "  build [-o path]              incremental native build\n"
        "  info                         print the resolved project\n"
        "  clean [--all]                remove build/ (--all: also .cyborg/)\n"
        "  platform [--flags]           the platform files chosen and what they say\n"
        "                               (--flags: classyc options, for @file)\n"
        "\n"
        "options:\n"
        "  --release, --profile NAME    build profile (default: debug)\n"
        "  -p PATH                      the manifest (default: search upwards)\n"
        "  -j N                         parallel compiles (default: CPUs)\n"
        "  --force                      rebuild everything\n"
        "  --platform NAME              use platforms/NAME.toml (or CLASSYC_PLATFORM)\n"
        "  -v, --verbose                print each command\n");
}

/* Parse ARGV into O; false (after a message) on a bad command line. */
bool parse_args(int argc, char **argv, Options *o) {
    if (argc < 2) return false;
    o.Command = argv[1];
    for (int i = 2; i < argc; i++) {
        String a = argv[i];
        if (a == "--") {
            for (int k = i + 1; k < argc; k++) o.ProgramArgs.Add((String) argv[k]);
            break;
        } else if (a == "--release") {
            o.Profile = "release";
        } else if (a == "--debug") {
            o.Profile = "debug";
        } else if (a == "--profile" || a == "-p" || a == "-o" || a == "-j" || a == "--platform") {
            if (i + 1 >= argc) {
                fprintf(stderr, "cyborg: %s needs a value\n", (const char *) a);
                return false;
            }
            String v = argv[++i];
            if (a == "--profile") o.Profile = v;
            else if (a == "-p") o.Manifest = v;
            else if (a == "-o") o.Output = v;
            else if (a == "--platform") o.Platform = v;
            else o.Jobs = atoi(v);
        } else if (a == "--aot") {
            o.Aot = true;
        } else if (a == "--all") {
            o.All = true;
        } else if (a == "--force") {
            o.Force = true;
        } else if (a == "--flags") {
            o.Flags = true;
        } else if (a == "-v" || a == "--verbose") {
            Proc.Verbose = true;
        } else if (a.StartsWith("-")) {
            fprintf(stderr, "cyborg: unknown option %s\n", (const char *) a);
            return false;
        } else if (o.Command == "init" && o.Name.Empty()) {
            o.Name = a;
        } else if (o.Command == "run" && o.File.Empty() && a.EndsWith(".cy")) {
            o.File = a;
        } else if (o.Command == "run") {
            /* the program's own arguments start here */
            for (int k = i; k < argc; k++) o.ProgramArgs.Add((String) argv[k]);
            break;
        } else {
            fprintf(stderr, "cyborg: unexpected argument %s\n", (const char *) a);
            return false;
        }
    }
    return true;
}

/* The project for O: the single file, -p, or the manifest found upwards. */
Project *load_project(Options *o) {
    if (!o.File.Empty()) {
        if (!File.IsFile(o.File)) throw new ProjectError(f"no such file: {o.File}");
        return Project.Single(o.File, o.Profile);
    }
    String path = o.Manifest;
    if (path.Empty()) path = Project.Find(".");
    if (path.Empty()) throw new ProjectError("no cyproj.toml or *.cyproj here or above (try `cyborg init`)");
    if (!File.IsFile(path)) throw new ProjectError(f"no such manifest: {path}");
    return Project.Load(path, o.Profile);
}

int cmd_init(Options *o) {
    String name = o.Name.Empty() ? Path.BaseName(Dir.Current()) : o.Name;
    if (File.Exists("cyproj.toml")) {
        fprintf(stderr, "cyborg: cyproj.toml already exists\n");
        return 1;
    }
    String manifest = f"name = \"{name}\"\nversion = \"0.1.0\"\n\n[compiler]\nwarn_copy = false\n\n[link]\nlibs = []\n";
    if (File.WriteText("cyproj.toml", manifest) != 0) {
        fprintf(stderr, "cyborg: can't write cyproj.toml: %s\n", strerror(errno));
        return 1;
    }
    printf("  created   cyproj.toml\n");
    if (!File.Exists("src/main.cy") && !File.Exists("main.cy")) {
        Dir.CreateAll("src");
        File.WriteText("src/main.cy", f"#include <stdio.h>\n\nint main(int argc, char **argv) {{\n    printf(\"hello from {name}\\n\");\n    return 0;\n}}\n");
        printf("  created   src/main.cy\n");
    }
    if (!File.Exists(".gitignore")) {
        File.WriteText(".gitignore", "build/\n");
        printf("  created   .gitignore\n");
    } else {
        String gi = File.ReadText(".gitignore");
        if (gi != null && !gi.Contains("build/")) File.AppendText(".gitignore", gi.EndsWith("\n") || gi.Empty() ? "build/\n" : "\nbuild/\n");
    }
    printf("next: cyborg run\n");
    return 0;
}

int cmd_build(Options *o, Toolchain *tools, Project *p) {
    Builder b = Builder(p, tools);
    if (o.Jobs > 0) b.Width = o.Jobs;
    b.Force = o.Force;
    fprintf(stderr, "cyborg: building %s (%s)\n", (const char *) p.Name, (const char *) p.Profile);
    fflush(stdout);
    return b.Build(o.Output);
}

int cmd_run(Options *o, Toolchain *tools, Project *p) {
    if (p.IsLib()) {
        fprintf(stderr, "cyborg: %s is a library (kind = \"lib\"): build it, or run a project that depends on it\n",
                (const char *) p.Name);
        return 1;
    }
    if (o.Aot) {
        Builder b = Builder(p, tools);
        if (o.Jobs > 0) b.Width = o.Jobs;
        b.Force = o.Force;
        int rc = b.Build(o.Output);
        if (rc != 0) return rc;
        auto argv = List<String>();
        argv.Add(o.Output.Empty() ? p.OutputPath() : Path.Absolute(o.Output));
        for (String a in o.ProgramArgs) argv.Add(a);
        return Proc.Exec(&argv);
    }
    Builder b = Builder(p, tools);
    int rc = b.Steps(&p.PreBuild, "pre");
    if (rc != 0) return rc;
    auto argv = List<String>();
    argv.Add(tools.Classyc);
    auto flags = p.CompilerFlags();
    for (String f in flags) argv.Add(f);
    argv.Add("-I" + tools.IncludeDir);
    for (String s in p.Sources) argv.Add(Path.Join(p.Root, s));
    /* the JIT can't load a ClassyC library (it has no AOT runtime), so a
       dependency's sources are compiled along with the program */
    auto deps = p.AllDeps();
    for (Project *d in deps)
        for (String s in d.Sources) argv.Add(Path.Join(d.Root, s));
    /* the libraries, as the platform resolved them (by path where it
       found a file; builtin ones are in classyc's process already) */
    auto missing = p.LibProblems("missing");
    for (String m in missing) fprintf(stderr, "cyborg: warning: library %s\n", (const char *) m);
    auto statics = p.LibProblems("static");
    for (String m in statics)
        fprintf(stderr, "cyborg: warning: library %s is static only: the JIT can't load it (try run --aot)\n", (const char *) m);
    auto jf = p.JitFlags();
    for (String f in jf) argv.Add(f);
    argv.Add("-eg");
    for (String a in o.ProgramArgs) argv.Add(a);
    return Proc.Exec(&argv);
}

void print_list(const char *label, List<String> *items) {
    printf("  %-11s", label);
    if (items.Count() == 0) printf(" -");
    for (String s in items) printf(" %s", (const char *) Proc.Quote(s));
    printf("\n");
}

int cmd_info(Options *o, Toolchain *tools, Project *p) {
    printf("project     %s %s (%s%s)\n", (const char *) p.Name, (const char *) p.Version, (const char *) p.Kind,
           p.IsLib() ? (p.IsShared() ? ", shared" : ", static") : "");
    printf("  manifest    %s\n", p.ManifestPath.Empty() ? "(single file)" : (const char *) p.ManifestPath);
    printf("  root        %s\n", (const char *) p.Root);
    printf("  profile     %s: -O%d%s\n", (const char *) p.Profile, p.Opt, p.Debug ? " debug" : "");
    print_list("sources", &p.Sources);
    auto cf = p.CompilerFlags();
    print_list("cflags", &cf);
    auto lf = p.LinkFlags();
    print_list("ldflags", &lf);
    auto libs = p.ResolveLibs();
    if (libs.Count() == 0) printf("  libs        -\n");
    for (int i = 0; i < libs.Count(); i++)
        printf("  %-11s %s\n", i == 0 ? "libs" : "", (const char *) libs.Get(i).Describe());
    auto deps = p.AllDeps();
    auto dep_names = List<String>();
    for (Project *d in deps) dep_names.Add(d.Name + " (" + Path.Relative(d.Root, p.Root) + ", " + d.LibType + ")");
    print_list("deps", &dep_names);
    print_list("pre_build", &p.PreBuild);
    print_list("post_build", &p.PostBuild);
    printf("  output      %s\n", (const char *) p.OutputPath());
    printf("toolchain\n");
    printf("  classyc     %s\n", (const char *) tools.Classyc);
    printf("  b2obj       %s\n", (const char *) tools.B2obj);
    printf("  cc          %s\n", (const char *) tools.Cc);
    printf("  include     %s\n", (const char *) tools.IncludeDir);
    printf("  runtime     %s\n", (const char *) tools.RuntimeDir);
    Platform *pl = p.Plat;
    printf("platform      %s (%s), %s\n", (const char *) pl.Name, (const char *) pl.Chain.Join(" < "), (const char *) pl.Triple);
    return 0;
}

int cmd_platform(Options *o, Toolchain *tools, Platform *pl) {
    if (o.Flags) {
        /* one option per line: a response file for classyc @FILE */
        auto f = pl.ClassycFlags();
        for (int i = 0; i < f.Count(); i++) {
            String w = f.Get(i);
            if (w == "-isystem" && i + 1 < f.Count()) {
                printf("-isystem %s\n", (const char *) Proc.Quote(f.Get(++i)));
            } else {
                printf("%s\n", (const char *) Proc.Quote(w));
            }
        }
        return 0;
    }
    printf("platform      %s\n", (const char *) pl.Name);
    printf("  description %s\n", (const char *) pl.Doc.GetString("description", ""));
    printf("  chain       %s\n", (const char *) pl.Chain.Join(" < "));
    for (int i = 0; i < pl.Layers.Count(); i++)
        printf("  %-11s %s\n", i == 0 ? "layers" : "", (const char *) pl.Layers.Get(i));
    print_list("searched", &pl.SearchDirs);
    printf("detected\n");
    printf("  os          %s\n", (const char *) pl.Os);
    printf("  arch        %s (%s)\n", (const char *) pl.Arch, (const char *) pl.Machine);
    printf("  distro      %s%s%s\n", pl.Distro.Empty() ? "-" : (const char *) pl.Distro,
           pl.DistroLike.Count() > 0 ? ", like " : "", (const char *) pl.DistroLike.Join(" "));
    printf("  libc        %s\n", (const char *) pl.Libc);
    printf("  triple      %s\n", (const char *) pl.Triple);
    printf("tools\n");
    printf("  cc          %s\n", (const char *) tools.Cc);
    printf("  ar          %s\n", (const char *) tools.Ar);
    printf("headers\n");
    auto hd = pl.HeaderDirs();
    print_list("system", &hd);
    auto fd = pl.FrameworkDirs();
    print_list("frameworks", &fd);
    printf("libraries\n");
    auto ld = pl.LibDirs();
    print_list("dirs", &ld);
    printf("  names       %s / %s\n", (const char *) pl.LibName("NAME", true), (const char *) pl.LibName("NAME", false));
    auto vers = pl.RawStrings("libs", "versioned");
    print_list("versioned", &vers);
    printf("link\n");
    auto ef = pl.Strings("link", "exe_flags");
    print_list("exe", &ef);
    auto sf = pl.SharedFlags("libNAME");
    print_list("shared", &sf);
    auto sl = pl.Strings("link", "system_libs");
    print_list("system_libs", &sl);
    String rp = pl.Rpath(pl.Str("link", "origin", ""));
    printf("  rpath       %s\n", rp.Empty() ? "-" : (const char *) rp);
    TomlValue *al = pl.Doc.Key("alias");
    auto names = List<String>();
    if (al != null)
        for (auto k, v in al.Fields) names.Add(k);
    print_list("aliases", &names);
    TomlValue *probes = pl.Doc.Key("probe");
    if (probes != null) {
        printf("probes\n");
        for (auto k, v in probes.Fields) {
            String val = pl.Var(k);
            printf("  %-11s %s\n", (const char *) k, val.Empty() ? "(empty)" : (const char *) val);
        }
    }
    return 0;
}

int cmd_clean(Options *o) {
    String path = o.Manifest.Empty() ? Project.Find(".") : o.Manifest;
    String root = path.Empty() ? Dir.Current() : Path.DirName(Path.Absolute(path));
    int rc = 0;
    String bdir = Path.Join(root, "build");
    if (File.Exists(bdir)) {
        printf("  remove    %s\n", (const char *) bdir);
        if (Dir.RemoveAll(bdir) != 0) rc = 1;
    }
    if (o.All) {
        String cdir = Path.Join(root, ".cyborg");
        if (File.Exists(cdir)) {
            printf("  remove    %s\n", (const char *) cdir);
            if (Dir.RemoveAll(cdir) != 0) rc = 1;
        }
    }
    return rc;
}

int main(int argc, char **argv) {
    Options o;
    if (argc >= 2 && (strcmp(argv[1], "-h") == 0 || strcmp(argv[1], "--help") == 0 || strcmp(argv[1], "help") == 0)) {
        usage(stdout);
        return 0;
    }
    if (argc >= 2 && (strcmp(argv[1], "--version") == 0 || strcmp(argv[1], "version") == 0)) {
        printf("cyborg %s\n", CYBORG_VERSION);
        return 0;
    }
    if (!parse_args(argc, argv, &o)) {
        usage(stderr);
        return 2;
    }
    if (o.Command == "init") return cmd_init(&o);
    if (o.Command == "clean") return cmd_clean(&o);
    if (o.Command != "run" && o.Command != "build" && o.Command != "info" && o.Command != "platform") {
        fprintf(stderr, "cyborg: unknown command %s\n", (const char *) o.Command);
        usage(stderr);
        return 2;
    }
    Toolchain tools = Toolchain((String) argv[0]);
    int rc = 1;
    try {
        if (o.Command == "platform") {
            /* the project's [platform] table counts when there is one */
            String mpath = o.Manifest.Empty() ? Project.Find(".") : o.Manifest;
            TomlValue *doc = mpath.Empty() ? null : Toml.ParseFile(mpath);
            defer delete doc;
            Platform *pl = Platform.Load(tools.PlatformDir, o.Platform, doc == null ? null : doc.Key("platform"));
            defer delete pl;
            tools.UsePlatform(pl);
            return cmd_platform(&o, &tools, pl);
        }
        Project *p = load_project(&o);
        defer delete p;
        Platform *pl = Platform.Load(tools.PlatformDir, o.Platform, p.Doc.Key("platform"));
        defer delete pl;
        tools.UsePlatform(pl);
        p.UsePlatform(pl);
        if (o.Command == "build") rc = cmd_build(&o, &tools, p);
        else if (o.Command == "run") rc = cmd_run(&o, &tools, p);
        else rc = cmd_info(&o, &tools, p);
    } catch (TomlError e) {
        fprintf(stderr, "%s\n", (const char *) e.ToString());
        return 1;
    } catch (ProjectError e) {
        fprintf(stderr, "%s\n", (const char *) e.ToString());
        return 1;
    } catch (PlatformError e) {
        fprintf(stderr, "%s\n", (const char *) e.ToString());
        return 1;
    }
    return rc;
}
