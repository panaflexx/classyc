/* cstktr-demangle.h — display names for MIR function names in stack
   traces ("Point_Poke__l" -> "Point.Poke").  Shared by the JIT trace
   (classyc-stacktrace.h) and the AOT runtime (mir-aot-runtime.c); no MIR
   dependencies.  Needs CSTKTR_NAME_BUF defined, <stdio.h>, <string.h>. */
#ifndef CSTKTR_DEMANGLE_H
#define CSTKTR_DEMANGLE_H

#ifndef CSTKTR_NAME_BUF
#define CSTKTR_NAME_BUF 512
#endif

/* Mirrors dwarf_display_name in b2obj.c. */
static char cstktr_demangle_buf[CSTKTR_NAME_BUF];

static const char *cstktr_demangle(const char *mir_name) {
    if (mir_name == NULL) return "<unknown>";

    /* __ctor_ClassName__params → ClassName.ClassName */
    if (strncmp(mir_name, "__ctor_", 7) == 0) {
        const char *cls = mir_name + 7;
        const char *sep = strstr(cls, "__");
        size_t clen = sep ? (size_t)(sep - cls) : strlen(cls);
        if (clen > 0 && clen < sizeof(cstktr_demangle_buf) / 3) {
            snprintf(cstktr_demangle_buf, sizeof(cstktr_demangle_buf),
                     "%.*s.%.*s", (int)clen, cls, (int)clen, cls);
            return cstktr_demangle_buf;
        }
    }
    /* __dtor_ClassName__params → ClassName.~ClassName */
    if (strncmp(mir_name, "__dtor_", 7) == 0) {
        const char *cls = mir_name + 7;
        const char *sep = strstr(cls, "__");
        size_t clen = sep ? (size_t)(sep - cls) : strlen(cls);
        if (clen > 0 && clen < sizeof(cstktr_demangle_buf) / 3) {
            snprintf(cstktr_demangle_buf, sizeof(cstktr_demangle_buf),
                     "%.*s.~%.*s", (int)clen, cls, (int)clen, cls);
            return cstktr_demangle_buf;
        }
    }
    /* ClassName_method__params → ClassName.method
       The mangled name is: <class> '_' <method> '__' <param-types>.
       Use the FIRST underscore as the class/method separator, since
       class names are single identifiers while method names may
       contain underscores (e.g. "nationwide_audit"). */
    {
        const char *dbl = strstr(mir_name, "__");
        if (dbl != NULL && dbl != mir_name) {
            const char *first_under = strchr(mir_name, '_');
            if (first_under != NULL && first_under > mir_name && first_under < dbl) {
                size_t clen = (size_t)(first_under - mir_name);
                size_t mlen = (size_t)(dbl - first_under - 1);
                if (clen > 0 && mlen > 0
                    && clen + mlen + 4 < sizeof(cstktr_demangle_buf)) {
                    snprintf(cstktr_demangle_buf, sizeof(cstktr_demangle_buf),
                             "%.*s.%.*s", (int)clen, mir_name, (int)mlen, first_under + 1);
                    return cstktr_demangle_buf;
                }
            }
        }
    }
    return mir_name;
}

#endif /* CSTKTR_DEMANGLE_H */
