/* toolchain.h — where classyc, b2obj, the headers and the AOT runtime
   sources are, found from cyborg's own location (like classyc-aot.sh):

     repo tree   <root>/bin/cyborg next to bin/classyc; headers in
                 <root>/include, runtime in <root>/src, MIR in <root>/ext/mir
     installed   <prefix>/bin/cyborg; headers in <prefix>/include/classyc,
                 runtime in <prefix>/share/classyc/runtime, MIR in
                 <prefix>/share/classyc/mir

   The platform files are <root>/platforms or <prefix>/share/classyc/platforms.

   CLASSYC, B2OBJ, CC and AR in the environment override the tools; the
   platform file names cc and ar otherwise. */

#ifndef CYBORG_TOOLCHAIN_H
#define CYBORG_TOOLCHAIN_H

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <limits.h>
#if defined(__APPLE__)
#include <mach-o/dyld.h>
#endif
#include "file.h"
#include "platform.h"

class Toolchain {
    String BinDir;       /* where classyc and b2obj are */
    String Classyc;
    String B2obj;
    String Cc;
    String Ar;           /* for static libraries */
    String IncludeDir;   /* ClassyC headers (list.h, ...) */
    String RuntimeDir;   /* mir-aot-runtime.c */
    String MirDir;       /* mir-tls.c and MIR headers */
    String PlatformDir;  /* the shipped platform files */
    bool Darwin;

    /* This executable's path: /proc/self/exe, the dyld path, or ARGV0
       searched on PATH. */
    static String SelfPath(String argv0) {
        char buf[PATH_MAX];
#if defined(__APPLE__)
        uint32_t size = sizeof buf;
        if (_NSGetExecutablePath(buf, &size) == 0) {
            char real[PATH_MAX];
            if (realpath(buf, real)) return (String) real;
            return (String) buf;
        }
#else
        long n = readlink("/proc/self/exe", buf, sizeof buf - 1);
        if (n > 0) {
            buf[n] = 0;
            return (String) buf;
        }
#endif
        if (argv0.Contains("/")) return Path.Absolute(argv0);
        const char *env = getenv("PATH");
        if (env) {
            String paths = env;
            auto dirs = paths.Split(":");
            defer delete dirs;
            for (String d in dirs) {
                String cand = Path.Join(d.Empty() ? "." : d, argv0);
                if (access(cand, X_OK) == 0) return Path.Absolute(cand);
            }
        }
        return argv0;
    }

    /* A tool: NAME next to cyborg, else NAME as found on PATH by exec. */
    String Tool(String name, const char *env) {
        const char *e = getenv(env);
        if (e && *e) return (String) e;
        String here = Path.Join(BinDir, name);
        if (access(here, X_OK) == 0) return here;
        return name;
    }

    Toolchain(String argv0) {
        String self = SelfPath(argv0);
        BinDir = Path.DirName(self);
        String up = Path.DirName(BinDir);
#if defined(__APPLE__)
        Darwin = true;
#else
        Darwin = false;
#endif
        if (File.IsFile(Path.Join(up, "include/list.h"))) {
            IncludeDir = Path.Join(up, "include");
            RuntimeDir = Path.Join(up, "src");
            MirDir = Path.Join(up, "ext/mir");
            PlatformDir = Path.Join(up, "platforms");
        } else {
            IncludeDir = Path.Join(up, "include/classyc");
            RuntimeDir = Path.Join(up, "share/classyc/runtime");
            MirDir = Path.Join(up, "share/classyc/mir");
            PlatformDir = Path.Join(up, "share/classyc/platforms");
        }
        Classyc = Tool("classyc", "CLASSYC");
        B2obj = Tool(Darwin ? "b2objmac" : "b2obj", "B2OBJ");
        const char *cc = getenv("CC");
        Cc = cc && *cc ? (String) cc : (String) "cc";
        const char *ar = getenv("AR");
        Ar = ar && *ar ? (String) ar : (String) "ar";
    }

    /* The platform's cc and ar, unless CC or AR is set. */
    void UsePlatform(Platform *p) {
        const char *cc = getenv("CC");
        if (!(cc && *cc)) Cc = p.Cc();
        const char *ar = getenv("AR");
        if (!(ar && *ar)) Ar = p.Ar();
    }

    /* A stamp that changes whenever the compiler is rebuilt: cached objects
       built by another classyc are stale. */
    String Stamp() {
        String which = Classyc.Contains("/") ? Classyc : Path.Join(BinDir, Classyc);
        return f"{which} {File.ModTime(which)} {File.ModTime(B2obj)}";
    }
};

#endif
