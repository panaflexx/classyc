/* MIR's rotate combine (ssa_combine -> x86 rol): every idiom form and amount
   must give the same bits as a rotate computed one bit at a time. */
#include <stdio.h>
#include <stdint.h>

static uint64_t slow64 (uint64_t x, int c) { while (c--) x = (x << 1) | (x >> 63); return x; }
static uint32_t slow32 (uint32_t x, int c) { while (c--) x = (x << 1) | (x >> 31); return x; }

#define R64(c) \
  static uint64_t o64_##c (uint64_t x) { return (x << c) | (x >> (64 - c)); } \
  static uint64_t r64_##c (uint64_t x) { return (x >> (64 - c)) | (x << c); } \
  static uint64_t x64_##c (uint64_t x) { return (x << c) ^ (x >> (64 - c)); } \
  static uint64_t a64_##c (uint64_t x) { return (x << c) + (x >> (64 - c)); }
#define R32(c) \
  static uint32_t o32_##c (uint32_t x) { return (x << c) | (x >> (32 - c)); } \
  static uint32_t x32_##c (uint32_t x) { return (x >> (32 - c)) ^ (x << c); }
R64 (1) R64 (13) R64 (32) R64 (63) R32 (1) R32 (7) R32 (16) R32 (31)

/* one half also used elsewhere: the shift must stay */
static uint64_t shared (uint64_t x, uint64_t *lo) { uint64_t a = x << 21; *lo = a; return a | (x >> 43); }
/* not a rotate: amounts don't add up, or signed right shift */
static uint64_t notrot1 (uint64_t x) { return (x << 3) | (x >> 60); }
static int64_t notrot2 (int64_t x) { return (int64_t) ((uint64_t) x << 8) | (x >> 56); }
/* a SipHash round */
static uint64_t rotl (uint64_t x, int b) { return (x << b) | (x >> (64 - b)); }

int main (void) {
  int bad = 0;
  uint64_t xs[] = {0, 1, 0x8000000000000001ULL, 0x0123456789abcdefULL, ~0ULL, 0xdeadbeefcafef00dULL};
  for (int k = 0; k < 6; k++) {
    uint64_t x = xs[k];
    uint32_t y = (uint32_t) (x ^ (x >> 29));
#define C64(c) bad += o64_##c (x) != slow64 (x, c); bad += r64_##c (x) != slow64 (x, c); \
               bad += x64_##c (x) != slow64 (x, c); bad += a64_##c (x) != slow64 (x, c);
#define C32(c) bad += o32_##c (y) != slow32 (y, c); bad += x32_##c (y) != slow32 (y, c);
    C64 (1) C64 (13) C64 (32) C64 (63) C32 (1) C32 (7) C32 (16) C32 (31)
    uint64_t lo, r = shared (x, &lo);
    bad += r != slow64 (x, 21) || lo != x << 21;
    bad += notrot1 (x) != ((x << 3) | (x >> 60));
    bad += notrot2 ((int64_t) x) != (int64_t) ((x << 8) | (uint64_t) ((int64_t) x >> 56));
    uint64_t v0 = x, v1 = ~x, v2 = x * 3, v3 = x ^ 0x55;
    for (int i = 0; i < 4; i++) {
      v0 += v1; v1 = rotl (v1, 13); v1 ^= v0; v0 = rotl (v0, 32);
      v2 += v3; v3 = rotl (v3, 16); v3 ^= v2;
      v0 += v3; v3 = rotl (v3, 21); v3 ^= v0;
      v2 += v1; v1 = rotl (v1, 17); v1 ^= v2; v2 = rotl (v2, 32);
    }
    uint64_t w0 = x, w1 = ~x, w2 = x * 3, w3 = x ^ 0x55;
    for (int i = 0; i < 4; i++) {
      w0 += w1; w1 = slow64 (w1, 13); w1 ^= w0; w0 = slow64 (w0, 32);
      w2 += w3; w3 = slow64 (w3, 16); w3 ^= w2;
      w0 += w3; w3 = slow64 (w3, 21); w3 ^= w0;
      w2 += w1; w1 = slow64 (w1, 17); w1 ^= w2; w2 = slow64 (w2, 32);
    }
    bad += v0 != w0 || v1 != w1 || v2 != w2 || v3 != w3;
  }
  printf ("%s (%d bad)\n", bad ? "FAIL" : "rotates ok", bad);
  return bad;
}
