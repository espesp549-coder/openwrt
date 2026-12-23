/*
 * Kernel check for xlite_gro: instead of "the addresses are those of one kernel", "the code and
 * the configuration this module depends on are those it was built against". Independent of the
 * module's revision: apply_kcheck.py puts it in the place of xg_fingerprint().
 *
 * The table (xlite_gro_kc.h) is made by gen_kc.py from the reference kernel's Image. At load:
 *  1. every function that is called has the address kallsyms gives for its name;
 *  2. every function in the table (called, or showing the layout of a struct that is used) has the
 *     same instructions. What moves with the addresses is replaced by what it points to: the
 *     target of a branch and a word holding a kernel address by symbol name and offset, a string by
 *     its text (a path by its file name). The kernel patches its own code at boot in one way only
 *     (CONFIG_ARM_PATCH_PHYS_VIRT; no jump labels, ftrace, kprobes or SMP alternatives in this
 *     configuration): those places are in the table, and there the patched byte has to be exactly
 *     the one that __pv_offset gives;
 *  3. every configuration option that any header included by the module mentions has the
 *     same value (from the kernel's own copy, CONFIG_IKCONFIG).
 * It reads only. On the first difference it writes one line to the log and the module is not loaded.
 */
#include XG_KC_FILE

#ifndef XG_KC_HOST			/* kc_host.c runs this same code on an Image file */
#include <linux/zlib.h>
#include <linux/vmalloc.h>
#include <asm/sections.h>
#define KC_WORD(a)	(*(const u32 *)(a))
#define KC_BYTE(a)	(*(const u8 *)(a))
#define KC_LOOKUP(n)	kallsyms_lookup_name(n)
#define KC_SPRINT(b, a)	sprint_symbol(b, a)
#define KC_PVBYTE()	((u32)__pv_offset >> 24)
#endif

#define KC_MIX(h, v)	(((h) ^ (v)) * 0x100000001b3ULL)
#define KC_INIT		0xcbf29ce484222325ULL

static unsigned long xg_kc_lo, xg_kc_hi, xg_kc_ro, xg_kc_roend;
static int xg_kc_own __initdata;	/* function of kallsyms.c: its tables have no symbol, and are different in every kernel */
static char xg_kc_buf[KSYM_SYMBOL_LEN + 32] __initdata;

static u64 __init xg_kc_str(u64 h, const char *s, unsigned int n)
{
	while (n--)
		h = KC_MIX(h, (u8)*s++);
	return KC_MIX(h, 0x100);
}

/* what an address means: symbol and offset, or the text of a string */
static u64 __init xg_kc_ref(u64 h, unsigned long a)
{
	unsigned long off, s = a, e;
	char *p, *plus = NULL;
	unsigned int n;

	KC_SPRINT(xg_kc_buf, a);
	for (p = xg_kc_buf; *p; p++)
		if (*p == '+')
			plus = p;
	if (!plus)
		return KC_MIX(h, 0x200);	/* no symbol: cannot match a table entry by accident */
	off = simple_strtoul(plus + 1, NULL, 16);
	if (off && a >= xg_kc_ro && a < xg_kc_roend) {
		if (xg_kc_own)
			return KC_MIX(h, 0x700);
		for (e = a; e < a + 200 && e < xg_kc_roend && KC_BYTE(e); e++) {
			u8 b = KC_BYTE(e);

			/* not a text (0x01 is KERN_SOH): a table. Its first two words, if they are no addresses */
			if (b > 126 || (b < ' ' && b != '\n' && b != '\t' && b != 1)) {
				for (e = a & ~3UL, s = e + 8; e < s && e + 4 <= xg_kc_roend; e += 4)
					h = KC_MIX(h, KC_WORD(e) >= xg_kc_lo && KC_WORD(e) <= xg_kc_hi ? 0x700 : KC_WORD(e));
				return KC_MIX(h, 0x701);
			}
			if (KC_BYTE(a) == '/' && b == '/')
				s = e + 1;
		}
		h = KC_MIX(h, 0x300);
		for (; s < e; s++)
			h = KC_MIX(h, KC_BYTE(s));
		return KC_MIX(h, 0x100);
	}
	n = plus - xg_kc_buf;		/* static variables are "name.1234", the number is arbitrary */
	for (p = plus; p > xg_kc_buf && p[-1] >= '0' && p[-1] <= '9'; p--)
		;
	if (p > xg_kc_buf && p < plus && p[-1] == '.')
		n = p - 1 - xg_kc_buf;
	return KC_MIX(xg_kc_str(h, xg_kc_buf, n), 0x10000 + (u64)off);
}

/* hash of a function; 0: not there. pv: positions patched at boot, ending with 0xffff */
static u64 __init xg_kc_func(const char *name, const u16 *pv)
{
	unsigned long a = KC_LOOKUP(name), t;
	unsigned int i, n;
	char *p;
	u64 h = KC_INIT;
	u32 w;

	if (a < xg_kc_lo || a >= xg_kc_hi || (a & 3))
		return 0;
	xg_kc_own = (name[0] == 'k' && name[1] == 'a') || !strcmp(name, "get_symbol_pos");
	KC_SPRINT(xg_kc_buf, a);
	for (p = xg_kc_buf; *p && *p != '/'; p++)
		;
	n = *p ? simple_strtoul(p + 1, NULL, 16) / 4 : 0;
	while (n && ((w = KC_WORD(a + 4 * (n - 1))) == 0 || w == 0xe1a00000))
		n--;			/* padding */
	if (!n || n > 8192)
		return 0;
	for (i = 0; i < n; i++) {
		w = KC_WORD(a + 4 * i);
		if (*pv == i) {
			pv++;
			if ((w & 0xff) != KC_PVBYTE())
				return 0;
			w = (w & ~0xffU) | 0x81;
		} else if (w >= xg_kc_lo && w <= xg_kc_hi) {	/* _end is an address too */
			h = xg_kc_ref(KC_MIX(h, 0x400), w);
			continue;
		} else if ((w >> 28) != 15 && ((w >> 25) & 7) == 5) {
			t = (u32)(a + 4 * i + 8 + ((u32)((w & 0xffffff) << 8) >> 6));
			if (w & 0x800000)
				t = (u32)(t - 0x4000000);
			if ((t < a || t >= a + 4 * n) && t >= xg_kc_lo && t < xg_kc_hi) {
				h = xg_kc_ref(KC_MIX(h, 0x500 + (w >> 24)), t);
				continue;
			}
		}
		h = KC_MIX(h, w);
	}
	return KC_MIX(h, n) ?: 1;
}

static int __init xg_kc_range(void)
{
	xg_kc_lo = KC_LOOKUP("_stext");
	xg_kc_hi = KC_LOOKUP("__bss_stop");
	xg_kc_ro = KC_LOOKUP("__start_rodata");
	xg_kc_roend = KC_LOOKUP("__end_rodata");
	return xg_kc_lo && xg_kc_hi > xg_kc_lo && xg_kc_ro && xg_kc_roend > xg_kc_ro;
}

/* Sum over the options that matter: "CONFIG_X=v" lines whose name is in xg_kc_opt (as 32-bit hashes). */
static u32 __init xg_kc_h32(u64 h)
{
	return (u32)(h ^ (h >> 32));
}

struct xg_kc_line {
	u64 name, all, sum;
	u8 pos, state;			/* state 0: name, 1: value, 2: comment */
};

static void __init xg_kc_cfg(struct xg_kc_line *l, const u8 *b, unsigned int n)
{
	for (; n--; b++) {
		if (*b == '\n') {
			if (l->state == 1) {
				u32 k = xg_kc_h32(l->name);
				unsigned int lo = 0, hi = ARRAY_SIZE(xg_kc_opt);

				while (lo < hi) {
					unsigned int m = (lo + hi) / 2;

					if (xg_kc_opt[m] < k)
						lo = m + 1;
					else
						hi = m;
				}
				if (lo < ARRAY_SIZE(xg_kc_opt) && xg_kc_opt[lo] == k)
					l->sum += KC_MIX(l->all, 0x600);
			}
			l->state = l->pos = 0;
			l->name = l->all = KC_INIT;
			continue;
		}
		if (!l->pos && *b == '#')
			l->state = 2;
		l->pos = 1;
		if (l->state == 2)
			continue;
		if (*b == '=')
			l->state = 1;
		if (!l->state)
			l->name = KC_MIX(l->name, *b);
		l->all = KC_MIX(l->all, *b);
	}
}

#ifndef XG_KC_HOST
static int __init xg_kc_config(u64 *sum)
{
	const u8 *c = (const u8 *)kallsyms_lookup_name("kernel_config_data");
	struct xg_kc_line l = { .name = KC_INIT, .all = KC_INIT };
	struct z_stream_s z;
	u8 *out;
	int r = -EINVAL;

	/* "IKCFG_ST", then gzip without name or other extras */
	if (!c || memcmp(c, "IKCFG_ST\x1f\x8b\x08\0", 12))
		return -EINVAL;
	memset(&z, 0, sizeof(z));
	z.workspace = vmalloc(zlib_inflate_workspacesize());
	out = vmalloc(PAGE_SIZE);
	if (!z.workspace || !out) {
		r = -ENOMEM;
		goto out;
	}
	z.next_in = c + 18;
	z.avail_in = 1 << 20;		/* it ends by itself, long before */
	if ((unsigned long)c + 18 + z.avail_in > xg_kc_roend)
		z.avail_in = xg_kc_roend - (unsigned long)c - 18;
	if (zlib_inflateInit2(&z, -MAX_WBITS) != Z_OK)
		goto out;
	do {
		z.next_out = out;
		z.avail_out = PAGE_SIZE;
		r = zlib_inflate(&z, 0);
		if (r != Z_OK && r != Z_STREAM_END)
			break;
		xg_kc_cfg(&l, out, PAGE_SIZE - z.avail_out);
	} while (r == Z_OK && z.total_out < (1 << 20));
	r = r == Z_STREAM_END ? 0 : -EINVAL;
	*sum = l.sum;
out:
	vfree(z.workspace);
	vfree(out);
	return r;
}

static int __init xg_kernel_check(void)
{
	const char *n = xg_kc_names, *known;
	unsigned int i;
	u64 h;

	if (strcmp(init_uts_ns.name.release, XG_KC_RELEASE)) {
		pr_err("xlite_gro: refused, kernel release %s is not " XG_KC_RELEASE "\n", init_uts_ns.name.release);
		return -ENOEXEC;
	}
	if (!xg_kc_range()) {
		pr_err("xlite_gro: refused, the kernel's symbol table is not usable\n");
		return -ENOEXEC;
	}
#define XG_KC_ADDR(sym)								\
	if ((unsigned long)&sym != kallsyms_lookup_name(#sym)) {		\
		pr_err("xlite_gro: refused, %s is not where the symbol table says\n", #sym);	\
		return -ENOEXEC;						\
	}
	XG_KC_CALLED(XG_KC_ADDR)
#undef XG_KC_ADDR
	for (i = 0; i < ARRAY_SIZE(xg_kc_hash); i++, n += strlen(n) + 1) {
		const u16 *pv = xg_kc_pv;

		while (*pv != 0xfffe && *pv != i)	/* function, positions, 0xffff; ... 0xfffe */
			while (*pv++ != 0xffff)
				;
		h = xg_kc_func(n, *pv == i ? pv + 1 : &xg_kc_nopv);
		if (h != (xg_kc_hash[i][0] | (u64)xg_kc_hash[i][1] << 32)) {
			pr_err("xlite_gro: refused, kernel function %s is %s (%s)\n", n,
			       h ? "different" : "missing or unreadable", init_uts_ns.name.version);
			return -ENOEXEC;
		}
	}
	i = xg_kc_config(&h);
	if (i || h != XG_KC_CONFIG) {
		pr_err("xlite_gro: refused, %s (%s)\n", i ? "cannot read the kernel configuration" :
		       "a kernel option that changes the structs is different", init_uts_ns.name.version);
		return -ENOEXEC;
	}
	known = strcmp(init_uts_ns.name.version, XG_KC_VERSION) ? "not the reference kernel, but the same code" : "the reference kernel";
	pr_info("xlite_gro: kernel check passed, %u functions: %s\n", (unsigned int)ARRAY_SIZE(xg_kc_hash), known);
	return 0;
}
#endif
