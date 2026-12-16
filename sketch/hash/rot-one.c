#include <stdint.h>
static inline uint64_t rotl (uint64_t x, int b) { return (x << b) | (x >> (64 - b)); }
uint64_t f (uint64_t x) { return rotl (x, 13); }
int main (void) { return f (1) == 8192 ? 0 : 1; }
