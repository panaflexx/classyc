/* copy-model-bench.c -- cost model for class-value copy strategies (gotcha 10).
 *
 * Models a class value  { String Name (12 chars); String Email (40 chars);
 * List<int> Xs (16 ints); int Id; }  copied and later destroyed, under:
 *   shallow   memcpy only (today: shares buffers, leaks)
 *   move      memcpy + zero the source; destroy of the moved-from is null checks
 *   deep      C++-style copy: malloc+memcpy each String and the List, free at destroy
 *   deep-sso  deep, but a String <= 15 chars is stored inline (C++ std::string SSO)
 *   rc        Swift-style: retain each buffer (non-atomic ++), release at destroy
 *   rc-atomic same with atomic increments/decrements (what Swift actually does)
 *   rc-shared rc-atomic with 2 threads copying the SAME object (cache-line ping-pong)
 *   borrow    pass a pointer to a non-inlined callee (Swift / proposed default)
 *   cow-write rc-atomic copy, then one write to Xs: unique check fails -> clone List
 *
 * Run:  gcc -O2 -pthread sketch/copy-model-bench.c -o /tmp/cmb && /tmp/cmb [list-length, default 16]
 * Expect: one ns/op line per strategy.
 */
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

typedef struct { long rc; size_t len; char s[]; } rcbuf;     /* rc header + chars */
typedef struct { long rc; int n, cap; int v[]; } rclist;
typedef struct { char *name, *email; int *xs; int n, cap, id; } obj;        /* plain */
typedef struct { rcbuf *name, *email; rclist *xs; int id; } robj;          /* refcounted */
typedef struct { char sso[16]; char *email; int *xs; int n, cap, id; } sobj; /* SSO name */

static double now (void) {
  struct timespec t;
  clock_gettime (CLOCK_MONOTONIC, &t);
  return t.tv_sec * 1e9 + t.tv_nsec;
}
static volatile long sink;
#define N 20000000L
#define REPORT(name, t0) printf ("%-10s %7.2f ns/op\n", name, (now () - (t0)) / N)

static char *sdup (const char *s) {
  size_t l = strlen (s) + 1;
  char *p = malloc (l);
  memcpy (p, s, l);
  return p;
}
__attribute__ ((noinline)) static long use_borrowed (const obj *o) { return o->id + o->n; }

static robj shared;
static void *rc_shared_worker (void *arg) {
  long acc = 0;
  for (long i = 0; i < N; i++) {
    robj c = shared;
    __atomic_fetch_add (&c.name->rc, 1, __ATOMIC_RELAXED);
    __atomic_fetch_add (&c.email->rc, 1, __ATOMIC_RELAXED);
    __atomic_fetch_add (&c.xs->rc, 1, __ATOMIC_RELAXED);
    acc += c.id;
    __atomic_fetch_sub (&c.name->rc, 1, __ATOMIC_ACQ_REL);
    __atomic_fetch_sub (&c.email->rc, 1, __ATOMIC_ACQ_REL);
    __atomic_fetch_sub (&c.xs->rc, 1, __ATOMIC_ACQ_REL);
  }
  sink += acc;
  return arg;
}

int main (int argc, char **argv) {
  int L = argc > 1 ? atoi (argv[1]) : 16; /* List<int> length */
  const char *nm = "Grace Hopper", *em = "grace.hopper@navy.example.org.long.addr";
  obj src = {sdup (nm), sdup (em), malloc (L * sizeof (int)), L, L, 7};
  for (int i = 0; i < L; i++) src.xs[i] = i;
  double t;

  t = now ();
  for (long i = 0; i < N; i++) {
    obj c;
    memcpy (&c, &src, sizeof c);
    sink += c.id;
    __asm__ volatile ("" ::: "memory");
  }
  REPORT ("shallow", t);

  t = now ();
  for (long i = 0; i < N; i++) {
    obj a = src, c;
    __asm__ volatile ("" : : "r"(&a) : "memory");
    memcpy (&c, &a, sizeof c);
    memset (&a, 0, sizeof a); /* source emptied */
    if (a.name) free (a.name); /* moved-from destroy: null checks only */
    if (a.email) free (a.email);
    if (a.xs) free (a.xs);
    sink += c.id;
    __asm__ volatile ("" ::: "memory");
  }
  REPORT ("move", t);

  t = now ();
  for (long i = 0; i < N; i++) {
    obj c = src;
    c.name = sdup (src.name);
    c.email = sdup (src.email);
    c.xs = malloc (src.cap * sizeof (int));
    memcpy (c.xs, src.xs, src.n * sizeof (int));
    sink += c.id + c.name[0];
    free (c.name), free (c.email), free (c.xs);
  }
  REPORT ("deep", t);

  sobj ssrc;
  strcpy (ssrc.sso, nm), ssrc.email = src.email, ssrc.xs = src.xs, ssrc.n = L, ssrc.cap = L;
  ssrc.id = 7;
  t = now ();
  for (long i = 0; i < N; i++) {
    sobj c = ssrc; /* name inline: no malloc */
    c.email = sdup (ssrc.email);
    c.xs = malloc (ssrc.cap * sizeof (int));
    memcpy (c.xs, ssrc.xs, ssrc.n * sizeof (int));
    sink += c.id + c.sso[0];
    free (c.email), free (c.xs);
  }
  REPORT ("deep-sso", t);

  robj r;
  r.name = malloc (sizeof (rcbuf) + 13), r.name->rc = 1, strcpy (r.name->s, nm);
  r.email = malloc (sizeof (rcbuf) + 41), r.email->rc = 1, strcpy (r.email->s, em);
  r.xs = malloc (sizeof (rclist) + L * sizeof (int)), r.xs->rc = 1, r.xs->n = r.xs->cap = L;
  r.id = 7;
  t = now ();
  for (long i = 0; i < N; i++) {
    robj c = r;
    __asm__ volatile ("" : : "r"(&c) : "memory");
    c.name->rc++, c.email->rc++, c.xs->rc++;
    __asm__ volatile ("" ::: "memory");
    sink += c.id;
    if (--c.name->rc == 0) free (c.name);
    if (--c.email->rc == 0) free (c.email);
    if (--c.xs->rc == 0) free (c.xs);
  }
  REPORT ("rc", t);

  t = now ();
  for (long i = 0; i < N; i++) {
    robj c = r;
    __atomic_fetch_add (&c.name->rc, 1, __ATOMIC_RELAXED);
    __atomic_fetch_add (&c.email->rc, 1, __ATOMIC_RELAXED);
    __atomic_fetch_add (&c.xs->rc, 1, __ATOMIC_RELAXED);
    sink += c.id;
    if (__atomic_fetch_sub (&c.name->rc, 1, __ATOMIC_ACQ_REL) == 1) free (c.name);
    if (__atomic_fetch_sub (&c.email->rc, 1, __ATOMIC_ACQ_REL) == 1) free (c.email);
    if (__atomic_fetch_sub (&c.xs->rc, 1, __ATOMIC_ACQ_REL) == 1) free (c.xs);
  }
  REPORT ("rc-atomic", t);

  shared = r;
  {
    pthread_t th[2];
    t = now ();
    for (int k = 0; k < 2; k++) pthread_create (&th[k], NULL, rc_shared_worker, NULL);
    for (int k = 0; k < 2; k++) pthread_join (th[k], NULL);
    REPORT ("rc-shared", t); /* both threads run N each, concurrently */
  }

  t = now ();
  for (long i = 0; i < N; i++) sink += use_borrowed (&src);
  REPORT ("borrow", t);

  t = now ();
  for (long i = 0; i < N; i++) {
    robj c = r;
    __atomic_fetch_add (&c.name->rc, 1, __ATOMIC_RELAXED);
    __atomic_fetch_add (&c.email->rc, 1, __ATOMIC_RELAXED);
    __atomic_fetch_add (&c.xs->rc, 1, __ATOMIC_RELAXED);
    if (__atomic_load_n (&c.xs->rc, __ATOMIC_ACQUIRE) != 1) { /* not unique: clone */
      rclist *nl = malloc (sizeof (rclist) + c.xs->cap * sizeof (int));
      memcpy (nl, c.xs, sizeof (rclist) + c.xs->n * sizeof (int));
      nl->rc = 1;
      __atomic_fetch_sub (&c.xs->rc, 1, __ATOMIC_ACQ_REL);
      c.xs = nl;
    }
    c.xs->v[0] = (int) i;
    sink += c.xs->v[0];
    if (__atomic_fetch_sub (&c.name->rc, 1, __ATOMIC_ACQ_REL) == 1) free (c.name);
    if (__atomic_fetch_sub (&c.email->rc, 1, __ATOMIC_ACQ_REL) == 1) free (c.email);
    if (__atomic_fetch_sub (&c.xs->rc, 1, __ATOMIC_ACQ_REL) == 1) free (c.xs);
  }
  REPORT ("cow-write", t);
  return 0;
}
