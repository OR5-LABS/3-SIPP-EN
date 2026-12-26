/* Packet kernels with and without the custom instructions: same C file, same flags, same
   packets, results compared. Two tasks:
     checksum : RFC 1071 Internet checksum of a 1500-byte buffer (32 bits at a time in both)
     forward  : per packet, read EtherType, protocol, destination address and port from the
                Ethernet/IPv4/UDP header, classify {protocol, port} with a 4-entry exact-match
                table and route the address with a 4-entry longest-prefix table */
#include <stdint.h>
int dhr_printf(const char *f, ...); uint32_t read_mtime(void);
#define LEN 1500
#define PK  64
static uint32_t buf[LEN / 4], pkt[PK][12];                   /* 2 bytes of padding, then the 14-byte Ethernet header */
static uint32_t rs[PK], rh[PK];
static inline uint32_t cksum(uint32_t s, uint32_t w) { uint32_t r; __asm__ (".insn r 0x0b, 1, 0, %0, %1, %2" : "=r"(r) : "r"(s), "r"(w)); return r; }
#define PEXT(w, off, len) ({ uint32_t r_; __asm__ (".insn r 0x0b, 0, %3, %0, %1, %2" : "=r"(r_) : "r"(w), "r"(off), "i"((len) - 1 + 4)); r_; })   /* +4: word as loaded (little-endian) */
static inline uint32_t bswap(uint32_t v) { return v << 24 | (v & 0xff00) << 8 | (v >> 8 & 0xff00) | v >> 24; }

static __attribute__((noinline)) uint32_t ck_scalar(const uint32_t *p, int n) {
  uint32_t s = 0, c = 0;
  for (int i = 0; i < n; i++) { s += p[i]; c += s < p[i]; }   /* 32-bit sum, carries counted */
  s = (s & 0xffff) + (s >> 16) + c; s = (s & 0xffff) + (s >> 16); s = (s & 0xffff) + (s >> 16); return s;
}
static __attribute__((noinline)) uint32_t ck_hw(const uint32_t *p, int n) { uint32_t s = 0; for (int i = 0; i < n; i++) s = cksum(s, p[i]); return s; }

/* rules; an exact-match key is protocol * 256 + destination port */
static const uint16_t key[4] = { 0x1100 + 53, 0x0600 + 80, 0x1100 + 123, 0x0600 + 22 }, act[4] = { 1, 2, 3, 4 };
static const uint32_t pfx[4] = { 0x0A000000, 0x0A010000, 0xC0A80100, 0 }; static const uint8_t plen[4] = { 8, 16, 24, 0 }; static const uint16_t nh[4] = { 10, 11, 12, 99 };
static uint32_t mask[4];

/* the header words as loaded from memory: little-endian load of network-order bytes */
static __attribute__((noinline)) void fwd_scalar(void) {
  for (int i = 0; i < PK; i++) {
    const uint8_t *h = (const uint8_t *)pkt[i] + 2; uint32_t r = 0;
    if ((h[12] << 8 | h[13]) == 0x0800) {
      uint32_t k = ((uint32_t)(h[23] & 0xff) << 8) + (h[36] << 8 | h[37]), d = bswap(pkt[i][8]), a = 0, n = 0; int best = -1;
      k &= 0xffff;
      for (int j = 0; j < 4; j++) if (key[j] == k) { a = 0x10000 | act[j]; break; }
      for (int j = 0; j < 4; j++) if ((d & mask[j]) == pfx[j] && (int)plen[j] > best) { best = plen[j]; n = 0x10000 | nh[j]; }
      r = a << 8 ^ n;
    }
    rs[i] = r;
  }
}
static __attribute__((noinline)) void fwd_hw(void) {
  for (int i = 0; i < PK; i++) {
    const uint32_t *w = pkt[i]; uint32_t r = 0;
    if (PEXT(w[3], 2, 2) == 0x0800) {
      uint32_t k = (PEXT(w[6], 1, 1) << 8) + PEXT(w[9], 2, 2), d = PEXT(w[8], 0, 4), a, n;
      k &= 0xffff;
      __asm__ (".insn r 0x0b, 3, 0, %0, %1, x0" : "=r"(a) : "r"(k)); __asm__ (".insn r 0x0b, 5, 0, %0, %1, x0" : "=r"(n) : "r"(d));
      r = a << 8 ^ n;
    }
    rh[i] = r;
  }
}
int main(void) {
  uint32_t x = 99, t[5]; int bad = 0;
  for (int i = 0; i < LEN / 4; i++) { x = x * 1103515245u + 12345u; buf[i] = (i % 7 == 0) ? 0xffffffffu : x; }
  for (int i = 0; i < PK; i++) { uint8_t *h = (uint8_t *)pkt[i] + 2; for (int j = 0; j < 42; j++) { x = x * 1103515245u + 12345u; h[j] = x >> 16; }
    if (i % 8) { h[12] = 8; h[13] = 0; }                                       /* IPv4, except one in eight */
    if (i % 5) { uint16_t v = key[x >> 20 & 3]; h[23] = v >> 8; h[36] = 0; h[37] = v; }   /* known flow */
    if (i % 3 == 0) { h[30] = 10; h[31] = i & 1; } else if (i % 3 == 1) { h[30] = 192; h[31] = 168; h[32] = 1; } }
  for (int j = 0; j < 4; j++) mask[j] = plen[j] ? ~0u << (32 - plen[j]) : 0;
#define MSET(s) { uint32_t a_ = key[s], b_ = act[s]; __asm__ volatile(".insn r 0x0b, 2, " #s ", x0, %0, %1" :: "r"(a_), "r"(b_)); a_ = pfx[s]; b_ = plen[s] | (uint32_t)nh[s] << 16; __asm__ volatile(".insn r 0x0b, 4, " #s ", x0, %0, %1" :: "r"(a_), "r"(b_)); }
  MSET(0) MSET(1) MSET(2) MSET(3)
  t[0] = read_mtime(); uint32_t c1 = ck_scalar(buf, LEN / 4); t[1] = read_mtime(); uint32_t c2 = ck_hw(buf, LEN / 4); t[2] = read_mtime(); fwd_scalar(); t[3] = read_mtime(); fwd_hw(); t[4] = read_mtime();
  bad += c1 != c2; uint32_t hsh = 0, hits = 0; for (int i = 0; i < PK; i++) { bad += rs[i] != rh[i]; hsh = hsh * 31 + rs[i]; hits += rs[i] >> 24 & 1; }
  dhr_printf("Internet checksum, %d bytes, cycles\n", LEN); dhr_printf("  scalar RV32IM    : %d\n", (int)(t[1] - t[0])); dhr_printf("  CKSUM            : %d\n", (int)(t[2] - t[1]));
  dhr_printf("Parse + classify + route, %d packets, cycles\n", PK); dhr_printf("  scalar RV32IM    : %d\n", (int)(t[3] - t[2])); dhr_printf("  PEXT/MATCH/LPM   : %d\n", (int)(t[4] - t[3]));
  dhr_printf("  checksum %d, table hits %d\n", (int)c1, (int)hits);
  dhr_printf(bad ? "ACCEL: FAIL\n" : "ACCEL: PASS\n");
  return 0;
}
