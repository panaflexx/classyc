/*
 * cy_hash.h — keyed hashing for ClassyC's hash tables (Map, Set, dict objects).
 *
 * A fixed hash (FNV-1a before) lets anyone who knows it choose keys that all
 * collide, and every lookup in the table then walks one long chain (hash
 * flooding: a few thousand chosen JSON keys or request parameters can cost
 * seconds).  So each table gets its own random 128-bit key when it is
 * created, and hashes with SipHash-1-3 under that key — the defence Rust,
 * Python and Ruby use.  Without the key, the hash of a string can't be
 * predicted, so colliding keys can't be prepared.
 *
 * The key lives in the table, not in a global: these headers are compiled
 * into every source file separately, and a table built in one file must hash
 * the same way when another file reads it.
 *
 * Keys come from a per-file generator seeded once from getentropy() (both
 * glibc and macOS have it); if that fails, from the clock and an address.
 */
#ifndef CY_HASH_H
#define CY_HASH_H

#include <stddef.h>
#include <stdint.h>
#include <string.h>
#include <time.h>
#include <stdatomic.h>

int getentropy (void *buf, size_t len);

typedef struct { uint64_t k0, k1; } cy_hash_key;

/* A macro, not a function, so the amount is a constant wherever it's used
   and the code generator turns the idiom into one rotate instruction. */
#define CY_ROTL(x, b) (((x) << (b)) | ((x) >> (64 - (b))))

#define CY_SIPROUND(v0, v1, v2, v3) do {                           \
    v0 += v1; v1 = CY_ROTL (v1, 13); v1 ^= v0; v0 = CY_ROTL (v0, 32); \
    v2 += v3; v3 = CY_ROTL (v3, 16); v3 ^= v2;                       \
    v0 += v3; v3 = CY_ROTL (v3, 21); v3 ^= v0;                       \
    v2 += v1; v1 = CY_ROTL (v1, 17); v1 ^= v2; v2 = CY_ROTL (v2, 32); \
  } while (0)

/* A little-endian 64-bit word at P.  Byte loads avoid alignment and strict
   aliasing requirements and give the same SipHash input on every host. */
static inline uint64_t cy_hash_load64 (const unsigned char *p) {
  return (uint64_t) p[0] | (uint64_t) p[1] << 8 | (uint64_t) p[2] << 16 | (uint64_t) p[3] << 24
         | (uint64_t) p[4] << 32 | (uint64_t) p[5] << 40 | (uint64_t) p[6] << 48 | (uint64_t) p[7] << 56;
}

static inline uint32_t cy_hash_load32 (const unsigned char *p) {
  return (uint32_t) p[0] | (uint32_t) p[1] << 8 | (uint32_t) p[2] << 16 | (uint32_t) p[3] << 24;
}

/* SipHash-c-d of DATA[0..LEN) under (K0, K1), using the reference's
   little-endian word loads on every host. */
static inline uint64_t cy_siphash (uint64_t k0, uint64_t k1, const void *data, size_t len,
                                   int c_rounds, int d_rounds) {
  const unsigned char *p = (const unsigned char *) data;
  uint64_t v0 = k0 ^ 0x736f6d6570736575ULL, v1 = k1 ^ 0x646f72616e646f6dULL;
  uint64_t v2 = k0 ^ 0x6c7967656e657261ULL, v3 = k1 ^ 0x7465646279746573ULL;
  uint64_t m, b = (uint64_t) len << 56;
  size_t i, full = len & ~(size_t) 7;
  int r;
  for (i = 0; i < full; i += 8) {
    m = cy_hash_load64 (p + i);
    v3 ^= m;
    for (r = 0; r < c_rounds; r++) CY_SIPROUND (v0, v1, v2, v3);
    v0 ^= m;
  }
  for (r = 0; i + r < len; r++) b |= (uint64_t) p[i + r] << (8 * r);
  v3 ^= b;
  for (r = 0; r < c_rounds; r++) CY_SIPROUND (v0, v1, v2, v3);
  v0 ^= b;
  v2 ^= 0xff;
  for (r = 0; r < d_rounds; r++) CY_SIPROUND (v0, v1, v2, v3);
  return v0 ^ v1 ^ v2 ^ v3;
}

/* The table hash: SipHash-1-3, rounds written out (the JIT doesn't unroll
   loops or inline deeply), key passed by pointer (a struct argument is a
   memory copy under MIR), and a straight-line path for the common
   key sizes 8 and 4 (ints, pointers, enums). */
#define CY_SIP_INIT(k)                                                         \
  uint64_t v0 = (k)->k0 ^ 0x736f6d6570736575ULL, v1 = (k)->k1 ^ 0x646f72616e646f6dULL; \
  uint64_t v2 = (k)->k0 ^ 0x6c7967656e657261ULL, v3 = (k)->k1 ^ 0x7465646279746573ULL
#define CY_SIP_COMPRESS(m)                                                     \
  v3 ^= (m); CY_SIPROUND (v0, v1, v2, v3); v0 ^= (m)
#define CY_SIP_FINISH                                                          \
  v2 ^= 0xff;                                                                  \
  CY_SIPROUND (v0, v1, v2, v3);                                                \
  CY_SIPROUND (v0, v1, v2, v3);                                                \
  CY_SIPROUND (v0, v1, v2, v3);                                                \
  return v0 ^ v1 ^ v2 ^ v3

/* SipHash-1-3 of one 8-byte word M (the hash of those 8 bytes). */
static inline uint64_t cy_hash_u64 (const cy_hash_key *k, uint64_t m) {
  CY_SIP_INIT (k);
  CY_SIP_COMPRESS (m);
  CY_SIP_COMPRESS ((uint64_t) 8 << 56);
  CY_SIP_FINISH;
}

/* SipHash-1-3 of a 1..7-byte input whose final block is B. */
static inline uint64_t cy_hash_short (const cy_hash_key *k, uint64_t b) {
  CY_SIP_INIT (k);
  CY_SIP_COMPRESS (b);
  CY_SIP_FINISH;
}

static inline uint64_t cy_hash_bytes (const cy_hash_key *k, const void *data, size_t len) {
  const unsigned char *p = (const unsigned char *) data;
  uint64_t m, b = (uint64_t) len << 56;
  size_t i;
  if (len == 8) return cy_hash_u64 (k, cy_hash_load64 (p));
  if (len == 4) return cy_hash_short (k, b | cy_hash_load32 (p));
  {
    CY_SIP_INIT (k);
    for (i = 0; i + 8 <= len; i += 8) {
      m = cy_hash_load64 (p + i);
      CY_SIP_COMPRESS (m);
    }
    switch (len - i) { /* tail bytes, little-endian */
    case 7: b |= (uint64_t) p[i + 6] << 48; /* fall through */
    case 6: b |= (uint64_t) p[i + 5] << 40; /* fall through */
    case 5: b |= (uint64_t) p[i + 4] << 32; /* fall through */
    case 4: b |= (uint64_t) p[i + 3] << 24; /* fall through */
    case 3: b |= (uint64_t) p[i + 2] << 16; /* fall through */
    case 2: b |= (uint64_t) p[i + 1] << 8;  /* fall through */
    case 1: b |= (uint64_t) p[i];           /* fall through */
    default: break;
    }
    CY_SIP_COMPRESS (b);
    CY_SIP_FINISH;
  }
}
static inline uint64_t cy_hash_str (const cy_hash_key *k, const char *s) {
  return cy_hash_bytes (k, s != NULL ? s : "", s != NULL ? strlen (s) : 0);
}

/* A fresh random key for a new table.  splitmix64 over a counter seeded
   once per file; initialization and counter advances are serialized. */
static uint64_t cy_hash_state;
static int cy_hash_seeded;
static atomic_int cy_hash_lock;

static inline uint64_t cy_hash_next (void) {
  uint64_t z = (cy_hash_state += 0x9E3779B97F4A7C15ULL);
  z = (z ^ (z >> 30)) * 0xBF58476D1CE4E5B9ULL;
  z = (z ^ (z >> 27)) * 0x94D049BB133111EBULL;
  return z ^ (z >> 31);
}

static inline cy_hash_key cy_hash_new_key (void) {
  cy_hash_key k;
  while (atomic_exchange (&cy_hash_lock, 1)) {}
  if (!cy_hash_seeded) {
    uint64_t s = 0;
    if (getentropy (&s, sizeof s) != 0 || s == 0)
      s = (uint64_t) time (NULL) ^ ((uint64_t) clock () << 32) ^ (uint64_t) (uintptr_t) &s;
    cy_hash_state = s;
    cy_hash_seeded = 1;
  }
  k.k0 = cy_hash_next ();
  k.k1 = cy_hash_next ();
  atomic_store (&cy_hash_lock, 0);
  return k;
}

#endif /* CY_HASH_H */
