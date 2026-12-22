/* Runs xlite_gro_kcheck.h itself, unchanged, on a kernel Image file.
 * kc_host gen   K.bin K.syms funcs.txt K.config options.txt pvbyte      table data for gen_kc.py
 * kc_host check K.bin K.syms K.config pvbyte                            as at load (needs the real xlite_gro_kc.h)
 * kc_host flip  K.bin K.syms K.config pvbyte                            every instruction of every function changed, one at a time
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>
typedef uint8_t u8; typedef uint16_t u16; typedef uint32_t u32; typedef uint64_t u64;
#define __init
#define __initdata
#define __initconst
#define KSYM_SYMBOL_LEN 256
#define ARRAY_SIZE(x) (sizeof(x) / sizeof((x)[0]))
#define simple_strtoul strtoul
#define XG_KC_HOST
static u8 *img; static u32 base, len, pvb;
static struct { u32 a; char *n; } *sy; static int ns;
static u8 KC_BYTE(unsigned long a) { return a - base < len ? img[a - base] : 0; }
static u32 KC_WORD(unsigned long a) { u32 w = 0; if (a - base < len) memcpy(&w, img + (a - base), 4); return w; }
static struct { char *n; u32 a; } *ht; static u32 hm;
static u32 hs(const char *s) { u32 h = 5381; while (*s) h = h * 33 ^ (u8)*s++; return h; }
static unsigned long KC_LOOKUP(const char *n) { for (u32 i = hs(n) & hm; ht[i].n; i = (i + 1) & hm) if (!strcmp(ht[i].n, n)) return ht[i].a; return 0; }
static int KC_SPRINT(char *b, unsigned long a)
{	/* kallsyms.c get_symbol_pos: the last address <= a, the first name of it, up to the next address */
	int lo = 0, hi = ns, i; u32 e = 0;
	if (!ns || a < sy[0].a) return sprintf(b, "0x%lx", a);
	while (hi - lo > 1) { int m = (lo + hi) / 2; if (sy[m].a <= a) lo = m; else hi = m; }
	while (lo && sy[lo - 1].a == sy[lo].a) lo--;
	for (i = lo + 1; i < ns; i++) if (sy[i].a > sy[lo].a) { e = sy[i].a; break; }
	return sprintf(b, "%s+0x%lx/0x%x", sy[lo].n, a - sy[lo].a, e - sy[lo].a);
}
#define KC_PVBYTE() pvb
#include "xlite_gro_kcheck.h"
static char *rd(const char *f, long *n) { FILE *p = fopen(f, "rb"); char *b; long s; if (!p) { perror(f); exit(2); } fseek(p, 0, 2); s = ftell(p); rewind(p); b = malloc(s + 1); if (fread(b, 1, s, p) != (size_t)s) exit(2); b[s] = 0; fclose(p); if (n) *n = s; return b; }
static void loadk(char **v)
{
	long n; char *b = rd(v[0], &n), *l; memcpy(&base, b, 4); img = (u8 *)b + 4; len = n - 4;
	b = rd(v[1], &n); sy = malloc(sizeof(*sy) * (n / 12 + 1));
	for (l = strtok(b, "\n"); l; l = strtok(NULL, "\n")) { sy[ns].a = strtoul(l, NULL, 16); sy[ns++].n = l + 11; }
	for (hm = 1; hm < 4u * ns; hm *= 2) ; ht = calloc(hm--, sizeof(*ht));
	for (int i = 0; i < ns; i++) { u32 k = hs(sy[i].n) & hm; while (ht[k].n && strcmp(ht[k].n, sy[i].n)) k = (k + 1) & hm; if (!ht[k].n) { ht[k].n = sy[i].n; ht[k].a = sy[i].a; } }
	if (!xg_kc_range()) { puts("REFUSED: no symbol table"); exit(1); }
}
static const u16 *pvof(unsigned i) { const u16 *p = xg_kc_pv; while (*p != 0xfffe && *p != i) while (*p++ != 0xffff) ; return *p == i ? p + 1 : &xg_kc_nopv; }
static u64 want(unsigned i) { return xg_kc_hash[i][0] | (u64)xg_kc_hash[i][1] << 32; }
static int check(const char *cfg, int all)
{
	const char *n = xg_kc_names; int bad = 0; unsigned i;
	for (i = 0; i < ARRAY_SIZE(xg_kc_hash); i++, n += strlen(n) + 1) { u64 h = xg_kc_func(n, pvof(i)); if (h != want(i)) { bad++; printf("REFUSED: function %s is %s\n", n, h ? "different" : "missing"); if (!all) return bad; } }
	if (cfg) { long l; char *b = rd(cfg, &l); struct xg_kc_line s = { KC_INIT, KC_INIT }; xg_kc_cfg(&s, (u8 *)b, l); if (s.sum != XG_KC_CONFIG) { bad++; puts("REFUSED: a kernel option that changes the structs is different"); } }
	if (!bad) printf("PASSED: %zu functions and the configuration\n", ARRAY_SIZE(xg_kc_hash));
	return bad;
}
int main(int c, char **v)
{
	if (c < 6) return 2;
	pvb = strtoul(v[c - 1], NULL, 0); loadk(v + 2);
	if (!strcmp(v[1], "gen")) {	/* xg_kc_pv/opt come from the placeholder table; pv positions: "func pos pos" lines */
		char *l, *s, *b = rd(v[4], NULL); long n;
		for (l = strtok_r(b, "\n", &s); l; l = strtok_r(NULL, "\n", &s)) {
			u16 pv[64]; int k = 0; char *q, *t, *nm = strtok_r(l, " ", &t); while ((q = strtok_r(NULL, " ", &t))) pv[k++] = atoi(q); pv[k] = 0xffff;
			printf("F %s %016llx\n", nm, (unsigned long long)xg_kc_func(nm, pv)); }
		b = rd(v[6], &n); for (l = strtok_r(b, "\n", &s); l; l = strtok_r(NULL, "\n", &s)) { u64 h = KC_INIT; for (char *q = l; *q; q++) h = KC_MIX(h, (u8)*q); printf("O %u\n", xg_kc_h16(h)); }
		return 0;
	}
	if (!strcmp(v[1], "sum")) { long l; char *b = rd(v[4], &l); struct xg_kc_line s = { KC_INIT, KC_INIT }; xg_kc_cfg(&s, (u8 *)b, l); printf("%016llx\n", (unsigned long long)s.sum); return 0; }
	if (!strcmp(v[1], "check")) return !!check(v[4], 1);
	if (!strcmp(v[1], "flip")) {
		const char *n = xg_kc_names; long tot = 0, miss = 0, data = 0; if (check(v[4], 1)) return 1;
		for (unsigned i = 0; i < ARRAY_SIZE(xg_kc_hash); i++, n += strlen(n) + 1) {
			u32 a = KC_LOOKUP(n), k, sz; KC_SPRINT(xg_kc_buf, a); sz = strtoul(strrchr(xg_kc_buf, '/') + 1, NULL, 16) / 4;
			while (sz && (!KC_WORD(a + 4 * sz - 4) || KC_WORD(a + 4 * sz - 4) == 0xe1a00000)) sz--;
			for (k = 0; k < sz; k++) { u32 o = KC_WORD(a + 4 * k); int lit = o >= xg_kc_lo && o < xg_kc_hi; for (int bit = 0; bit < 32; bit++) { u8 *p = img + (a - base) + 4 * k; p[bit / 8] ^= 1 << (bit & 7); tot++;
				if (xg_kc_func(n, pvof(i)) == want(i)) { if (lit) data++; else miss++; char x[300]; strcpy(x, xg_kc_buf); printf("NOT NOTICED (%s): %s+0x%x %08x bit %d, %s\n", lit ? "address word" : "INSTRUCTION", n, 4 * k, o, bit, x); } p[bit / 8] ^= 1 << (bit & 7); } } }
		printf("%ld one-bit changes in %zu functions. Not noticed: %ld in instructions and constants, %ld in address words (another flag or text of the same name)\n", tot, ARRAY_SIZE(xg_kc_hash), miss, data); return !!miss; }
	return 2;
}
