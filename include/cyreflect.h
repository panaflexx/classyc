/* Copyright 2025 Roger Davenport */
/* MIT Licensed */

/* ============================================================================
 * cyreflect.h — TypeInfo-driven runtime helpers for ClassyC (OOP Stage 2c).
 *
 * Compiler-internal runtime, like cyexc.h: user programs never include it.
 * The JIT driver resolves these by name; AOT links them from
 * mir-aot-runtime.c.  Include after cstring.h and dict.h.
 *
 *   char *cy_json_obj (const void *obj, const void *type)
 *
 * Serializes the object at OBJ, described by TYPE (a TypeInfo record from
 * typeinfo<T>(), see the prelude in parser.c), to a malloc'd JSON string.
 * `json (obj)` calls it and registers the result with the String arena.
 *
 * Mapping:
 *   integers, enums, float/double   -> numbers (non-finite -> null)
 *   bool                            -> true / false
 *   String, char*, char[N]          -> strings (NULL -> null)
 *   class / struct (value)          -> object, fields in layout order
 *   class / struct pointer          -> object, or null for NULL / a cycle
 *   T[N]                            -> array
 *   List<T>, Set<T>                 -> array of the live elements
 *   Map<K, V>                       -> object (keys as strings)
 *   dict                            -> the dict's own JSON
 *   other pointers, unions, funcs   -> null
 * ========================================================================== */

#ifndef C2M_CYREFLECT_H
#define C2M_CYREFLECT_H

#ifndef C2M_REFLECT_API
#define C2M_REFLECT_API static
#endif

#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

/* Mirror of the prelude's TypeInfo / FieldInfo classes. */
typedef struct cy_rt_type cy_rt_type_t;
typedef struct { const char *Name; cy_rt_type_t *Type; unsigned long Offset; } cy_rt_field_t;
struct cy_rt_type {
  const char *Name;
  unsigned long Size;
  int Kind;
  cy_rt_type_t *Elem;
  cy_rt_field_t *Fields;
  int NFields;
  cy_rt_type_t *Base;
};

/* TypeKind_* in the prelude. */
enum { CY_TK_BASIC = 1, CY_TK_POINTER, CY_TK_STRUCT, CY_TK_CLASS, CY_TK_ENUM, CY_TK_ARRAY,
       CY_TK_FUNCTION, CY_TK_UNION, CY_TK_OTHER };

#define CY_JSON_MAX_DEPTH 64

typedef struct {
  char *buf;
  size_t len, cap;
  int oom;
  const void *path[CY_JSON_MAX_DEPTH]; /* objects on the current pointer path */
  int depth;
} cy__jbuf;

static void cy__jput (cy__jbuf *b, const char *s, size_t n) {
  if (b->oom) return;
  if (b->len + n + 1 > b->cap) {
    size_t nc = b->cap ? b->cap : 256;
    char *nb;
    while (b->len + n + 1 > nc) nc *= 2;
    nb = (char *) realloc (b->buf, nc);
    if (nb == NULL) { b->oom = 1; return; }
    b->buf = nb;
    b->cap = nc;
  }
  memcpy (b->buf + b->len, s, n);
  b->len += n;
  b->buf[b->len] = '\0';
}

static void cy__jputs (cy__jbuf *b, const char *s) { cy__jput (b, s, strlen (s)); }

static void cy__jstr (cy__jbuf *b, const char *s, size_t n) {
  static const char hex[] = "0123456789abcdef";
  cy__jput (b, "\"", 1);
  for (size_t i = 0; i < n; i++) {
    unsigned char c = (unsigned char) s[i];
    char esc[7];
    if (c == '"' || c == '\\') {
      esc[0] = '\\'; esc[1] = (char) c;
      cy__jput (b, esc, 2);
    } else if (c < 0x20) {
      const char *e = c == '\n' ? "\\n" : c == '\t' ? "\\t" : c == '\r' ? "\\r"
                      : c == '\b' ? "\\b" : c == '\f' ? "\\f" : NULL;
      if (e != NULL) {
        cy__jputs (b, e);
      } else {
        esc[0] = '\\'; esc[1] = 'u'; esc[2] = '0'; esc[3] = '0';
        esc[4] = hex[c >> 4]; esc[5] = hex[c & 15];
        cy__jput (b, esc, 6);
      }
    } else {
      cy__jput (b, (const char *) &s[i], 1);
    }
  }
  cy__jput (b, "\"", 1);
}

static int cy__name_is (const cy_rt_type_t *t, const char *n) {
  return t != NULL && t->Name != NULL && strcmp (t->Name, n) == 0;
}

static int cy__name_prefix (const cy_rt_type_t *t, const char *p) {
  return t != NULL && t->Name != NULL && strncmp (t->Name, p, strlen (p)) == 0;
}

static const cy_rt_field_t *cy__field (const cy_rt_type_t *t, const char *n) {
  for (int i = 0; t != NULL && i < t->NFields; i++)
    if (strcmp (t->Fields[i].Name, n) == 0) return &t->Fields[i];
  return NULL;
}

static int cy__char_type_p (const cy_rt_type_t *t) {
  return cy__name_is (t, "char") || cy__name_is (t, "signed char")
         || cy__name_is (t, "unsigned char");
}

static void cy__jvalue (cy__jbuf *b, const char *p, const cy_rt_type_t *t);

static void cy__jnumber_int (cy__jbuf *b, const char *p, const cy_rt_type_t *t) {
  char tmp[32];
  int uns = cy__name_prefix (t, "unsigned") || cy__name_is (t, "bool");
  if (uns) {
    unsigned long long v = t->Size == 1 ? *(const unsigned char *) p
                           : t->Size == 2 ? *(const unsigned short *) p
                           : t->Size == 4 ? *(const unsigned int *) p
                                          : *(const unsigned long long *) p;
    snprintf (tmp, sizeof (tmp), "%llu", v);
  } else {
    long long v = t->Size == 1 ? *(const signed char *) p
                  : t->Size == 2 ? *(const short *) p
                  : t->Size == 4 ? *(const int *) p
                                 : *(const long long *) p;
    snprintf (tmp, sizeof (tmp), "%lld", v);
  }
  cy__jputs (b, tmp);
}

static void cy__jdouble (cy__jbuf *b, double d, int digits) {
  char tmp[40];
  if (!isfinite (d)) { cy__jputs (b, "null"); return; }
  snprintf (tmp, sizeof (tmp), "%.*g", digits, d);
  cy__jputs (b, tmp);
}

static void cy__jbasic (cy__jbuf *b, const char *p, const cy_rt_type_t *t) {
  if (cy__name_is (t, "String")) {
    const char *s = *(const char *const *) p;
    if (s == NULL) cy__jputs (b, "null");
    else cy__jstr (b, s, strlen (s));
  } else if (cy__name_is (t, "bool")) {
    cy__jputs (b, *(const unsigned char *) p ? "true" : "false");
  } else if (cy__name_is (t, "float")) {
    cy__jdouble (b, *(const float *) p, 9);
  } else if (cy__name_is (t, "double")) {
    cy__jdouble (b, *(const double *) p, 17);
  } else if (cy__name_is (t, "long double")) {
    cy__jdouble (b, (double) *(const long double *) p, 17);
  } else if (cy__name_is (t, "void") || t->Size == 0 || t->Size > 8) {
    cy__jputs (b, "null");
  } else {
    cy__jnumber_int (b, p, t);
  }
}

/* N elements of type ET laid out from P. */
static void cy__jarray (cy__jbuf *b, const char *p, const cy_rt_type_t *et, long n) {
  cy__jput (b, "[", 1);
  for (long i = 0; i < n && p != NULL; i++) {
    if (i) cy__jput (b, ",", 1);
    cy__jvalue (b, p + (size_t) i * et->Size, et);
  }
  cy__jput (b, "]", 1);
}

/* A map key: strings as-is, anything else as its JSON text in quotes. */
static void cy__jkey (cy__jbuf *b, const char *p, const cy_rt_type_t *kt) {
  if (cy__name_is (kt, "String")
      || (kt->Kind == CY_TK_POINTER && kt->Elem != NULL && cy__char_type_p (kt->Elem))) {
    const char *s = *(const char *const *) p;
    cy__jstr (b, s ? s : "", s ? strlen (s) : 0);
  } else {
    cy__jbuf kb = {0};
    cy__jvalue (&kb, p, kt);
    cy__jstr (b, kb.buf ? kb.buf : "", kb.len);
    free (kb.buf);
  }
}

/* List<T> / Set<T> / Map<K,V> by their dense layout; 0 if T is not one. */
static int cy__jcollection (cy__jbuf *b, const char *p, const cy_rt_type_t *t) {
  const cy_rt_field_t *data, *len, *keys, *vals, *dead;
  if (cy__name_prefix (t, "List<") && (data = cy__field (t, "data")) != NULL
      && (len = cy__field (t, "length")) != NULL && data->Type->Elem != NULL) {
    cy__jarray (b, *(const char *const *) (p + data->Offset), data->Type->Elem,
                *(const int *) (p + len->Offset));
    return 1;
  }
  /* Set and Map leave holes on Remove: entries are [0, top), skipping
     dead[i] (see set.h / map.h). */
  if (cy__name_prefix (t, "Set<") && (data = cy__field (t, "dense")) != NULL
      && (len = cy__field (t, "top")) != NULL && (dead = cy__field (t, "dead")) != NULL
      && data->Type->Elem != NULL) {
    const cy_rt_type_t *et = data->Type->Elem;
    const char *dp = *(const char *const *) (p + data->Offset);
    const unsigned char *dd = *(const unsigned char *const *) (p + dead->Offset);
    int n = *(const int *) (p + len->Offset), first = 1;
    cy__jput (b, "[", 1);
    for (int i = 0; i < n && dp != NULL; i++) {
      if (dd != NULL && dd[i]) continue;
      if (!first) cy__jput (b, ",", 1);
      first = 0;
      cy__jvalue (b, dp + (size_t) i * et->Size, et);
    }
    cy__jput (b, "]", 1);
    return 1;
  }
  if (cy__name_prefix (t, "Map<") && (keys = cy__field (t, "keys")) != NULL
      && (vals = cy__field (t, "vals")) != NULL && (len = cy__field (t, "top")) != NULL
      && (dead = cy__field (t, "dead")) != NULL
      && keys->Type->Elem != NULL && vals->Type->Elem != NULL) {
    const cy_rt_type_t *kt = keys->Type->Elem, *vt = vals->Type->Elem;
    const char *kp = *(const char *const *) (p + keys->Offset);
    const char *vp = *(const char *const *) (p + vals->Offset);
    const unsigned char *dd = *(const unsigned char *const *) (p + dead->Offset);
    int n = *(const int *) (p + len->Offset), first = 1;
    cy__jput (b, "{", 1);
    for (int i = 0; i < n && kp != NULL && vp != NULL; i++) {
      if (dd != NULL && dd[i]) continue;
      if (!first) cy__jput (b, ",", 1);
      first = 0;
      cy__jkey (b, kp + (size_t) i * kt->Size, kt);
      cy__jput (b, ":", 1);
      cy__jvalue (b, vp + (size_t) i * vt->Size, vt);
    }
    cy__jput (b, "}", 1);
    return 1;
  }
  return 0;
}

static void cy__jobject (cy__jbuf *b, const char *p, const cy_rt_type_t *t) {
  if (b->depth >= CY_JSON_MAX_DEPTH) { cy__jputs (b, "null"); return; }
  b->path[b->depth++] = p;
  if (!cy__jcollection (b, p, t)) {
    cy__jput (b, "{", 1);
    for (int i = 0; i < t->NFields; i++) {
      const cy_rt_field_t *f = &t->Fields[i];
      if (i) cy__jput (b, ",", 1);
      cy__jstr (b, f->Name, strlen (f->Name));
      cy__jput (b, ":", 1);
      cy__jvalue (b, p + f->Offset, f->Type);
    }
    cy__jput (b, "}", 1);
  }
  b->depth--;
}

static void cy__jvalue (cy__jbuf *b, const char *p, const cy_rt_type_t *t) {
  if (t == NULL || p == NULL) { cy__jputs (b, "null"); return; }
  switch (t->Kind) {
  case CY_TK_BASIC: cy__jbasic (b, p, t); return;
  case CY_TK_ENUM: cy__jnumber_int (b, p, t); return;
  case CY_TK_STRUCT:
  case CY_TK_CLASS: cy__jobject (b, p, t); return;
  case CY_TK_ARRAY:
    if (t->Elem != NULL && cy__char_type_p (t->Elem)) {
      size_t n = 0;
      while (n < t->Size && p[n] != '\0') n++;
      cy__jstr (b, p, n);
    } else if (t->Elem != NULL && t->Elem->Size > 0) {
      cy__jarray (b, p, t->Elem, (long) (t->Size / t->Elem->Size));
    } else {
      cy__jputs (b, "null");
    }
    return;
  case CY_TK_POINTER: {
    const char *q = *(const char *const *) p;
    const cy_rt_type_t *et = t->Elem;
    if (q == NULL || et == NULL) { cy__jputs (b, "null"); return; }
    if (cy__char_type_p (et)) { cy__jstr (b, q, strlen (q)); return; }
    if (et->Kind == CY_TK_CLASS || et->Kind == CY_TK_STRUCT) {
      for (int i = 0; i < b->depth; i++)
        if (b->path[i] == q) { cy__jputs (b, "null"); return; } /* cycle */
      cy__jobject (b, q, et);
      return;
    }
    cy__jputs (b, "null");
    return;
  }
  case CY_TK_OTHER:
#ifdef DICT_H
    if (cy__name_is (t, "dict")) {
      const DictValue *dv = *(const DictValue *const *) p;
      char *s = dv != NULL ? dict_serialize_json_heap (dv, 0) : NULL;
      if (s == NULL) { cy__jputs (b, "null"); return; }
      cy__jputs (b, s);
      free (s);
      return;
    }
#endif
    cy__jputs (b, "null");
    return;
  default: cy__jputs (b, "null"); return;
  }
}

C2M_REFLECT_API char *cy_json_obj (const void *obj, const void *type) {
  cy__jbuf b;
  memset (&b, 0, sizeof (b));
  if (obj == NULL) {
    cy__jputs (&b, "null");
  } else {
    const cy_rt_type_t *t = (const cy_rt_type_t *) type;
    cy__jobject (&b, (const char *) obj, t);
  }
  if (b.oom) { free (b.buf); return NULL; }
  return b.buf;
}

#endif /* C2M_CYREFLECT_H */
