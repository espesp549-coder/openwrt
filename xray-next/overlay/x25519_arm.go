// X25519 for 32-bit CPUs.

package ecdh

// fe10 is an element of GF(2^255-19) in limbs of 26 and 25 bits in turn. The
// 51-bit limbs of the generic code need 64x64-bit multiplications, which a
// 32-bit CPU has to put together from four of its own and a function call.
//
// mul, square and mul121666 return limbs below 1.1*2^26 (2^25), add and sub
// of such ones stay below 3.1*2^26 (2^25), and that is what mul takes.
type fe10 [10]uint32

func (r *fe10) add(f, g *fe10) {
	for i := range r {
		r[i] = f[i] + g[i]
	}
}

func (r *fe10) sub(f, g *fe10) {
	r[0] = f[0] + 0x7ffffda - g[0]
	r[1] = f[1] + 0x3fffffe - g[1]
	r[2] = f[2] + 0x7fffffe - g[2]
	r[3] = f[3] + 0x3fffffe - g[3]
	r[4] = f[4] + 0x7fffffe - g[4]
	r[5] = f[5] + 0x3fffffe - g[5]
	r[6] = f[6] + 0x7fffffe - g[6]
	r[7] = f[7] + 0x3fffffe - g[7]
	r[8] = f[8] + 0x7fffffe - g[8]
	r[9] = f[9] + 0x3fffffe - g[9]
}

func (r *fe10) swap(f *fe10, bit uint32) {
	m := -bit
	for i := range r {
		t := m & (r[i] ^ f[i])
		r[i] ^= t
		f[i] ^= t
	}
}

func (r *fe10) mul121666(f *fe10) {
	h0 := uint64(f[0]) * 121666
	h1 := uint64(f[1]) * 121666
	h2 := uint64(f[2]) * 121666
	h3 := uint64(f[3]) * 121666
	h4 := uint64(f[4]) * 121666
	h5 := uint64(f[5]) * 121666
	h6 := uint64(f[6]) * 121666
	h7 := uint64(f[7]) * 121666
	h8 := uint64(f[8]) * 121666
	h9 := uint64(f[9]) * 121666
	r[0] = uint32(h0) & (1<<26 - 1)
	h1 += h0 >> 26
	r[1] = uint32(h1) & (1<<25 - 1)
	h2 += h1 >> 25
	r[2] = uint32(h2) & (1<<26 - 1)
	h3 += h2 >> 26
	r[3] = uint32(h3) & (1<<25 - 1)
	h4 += h3 >> 25
	r[4] = uint32(h4) & (1<<26 - 1)
	h5 += h4 >> 26
	r[5] = uint32(h5) & (1<<25 - 1)
	h6 += h5 >> 25
	r[6] = uint32(h6) & (1<<26 - 1)
	h7 += h6 >> 26
	r[7] = uint32(h7) & (1<<25 - 1)
	h8 += h7 >> 25
	r[8] = uint32(h8) & (1<<26 - 1)
	h9 += h8 >> 26
	r[9] = uint32(h9) & (1<<25 - 1)
	c := 19*(h9>>25) + uint64(r[0])
	r[0] = uint32(c) & (1<<26 - 1)
	r[1] += uint32(c >> 26)
}

func (r *fe10) mul(f, g *fe10) {
	f0, g0 := f[0], g[0]
	f1, g1 := f[1], g[1]
	f2, g2 := f[2], g[2]
	f3, g3 := f[3], g[3]
	f4, g4 := f[4], g[4]
	f5, g5 := f[5], g[5]
	f6, g6 := f[6], g[6]
	f7, g7 := f[7], g[7]
	f8, g8 := f[8], g[8]
	f9, g9 := f[9], g[9]
	x1 := 19 * g1
	x2 := 19 * g2
	x3 := 19 * g3
	x4 := 19 * g4
	x5 := 19 * g5
	x6 := 19 * g6
	x7 := 19 * g7
	x8 := 19 * g8
	x9 := 19 * g9
	t1 := 2 * f1
	t3 := 2 * f3
	t5 := 2 * f5
	t7 := 2 * f7
	t9 := 2 * f9
	h0 := uint64(f0)*uint64(g0) + uint64(t1)*uint64(x9) + uint64(f2)*uint64(x8) + uint64(t3)*uint64(x7) + uint64(f4)*uint64(x6) + uint64(t5)*uint64(x5) + uint64(f6)*uint64(x4) + uint64(t7)*uint64(x3) + uint64(f8)*uint64(x2) + uint64(t9)*uint64(x1)
	h1 := uint64(f0)*uint64(g1) + uint64(f1)*uint64(g0) + uint64(f2)*uint64(x9) + uint64(f3)*uint64(x8) + uint64(f4)*uint64(x7) + uint64(f5)*uint64(x6) + uint64(f6)*uint64(x5) + uint64(f7)*uint64(x4) + uint64(f8)*uint64(x3) + uint64(f9)*uint64(x2)
	h2 := uint64(f0)*uint64(g2) + uint64(t1)*uint64(g1) + uint64(f2)*uint64(g0) + uint64(t3)*uint64(x9) + uint64(f4)*uint64(x8) + uint64(t5)*uint64(x7) + uint64(f6)*uint64(x6) + uint64(t7)*uint64(x5) + uint64(f8)*uint64(x4) + uint64(t9)*uint64(x3)
	h3 := uint64(f0)*uint64(g3) + uint64(f1)*uint64(g2) + uint64(f2)*uint64(g1) + uint64(f3)*uint64(g0) + uint64(f4)*uint64(x9) + uint64(f5)*uint64(x8) + uint64(f6)*uint64(x7) + uint64(f7)*uint64(x6) + uint64(f8)*uint64(x5) + uint64(f9)*uint64(x4)
	h4 := uint64(f0)*uint64(g4) + uint64(t1)*uint64(g3) + uint64(f2)*uint64(g2) + uint64(t3)*uint64(g1) + uint64(f4)*uint64(g0) + uint64(t5)*uint64(x9) + uint64(f6)*uint64(x8) + uint64(t7)*uint64(x7) + uint64(f8)*uint64(x6) + uint64(t9)*uint64(x5)
	h5 := uint64(f0)*uint64(g5) + uint64(f1)*uint64(g4) + uint64(f2)*uint64(g3) + uint64(f3)*uint64(g2) + uint64(f4)*uint64(g1) + uint64(f5)*uint64(g0) + uint64(f6)*uint64(x9) + uint64(f7)*uint64(x8) + uint64(f8)*uint64(x7) + uint64(f9)*uint64(x6)
	h6 := uint64(f0)*uint64(g6) + uint64(t1)*uint64(g5) + uint64(f2)*uint64(g4) + uint64(t3)*uint64(g3) + uint64(f4)*uint64(g2) + uint64(t5)*uint64(g1) + uint64(f6)*uint64(g0) + uint64(t7)*uint64(x9) + uint64(f8)*uint64(x8) + uint64(t9)*uint64(x7)
	h7 := uint64(f0)*uint64(g7) + uint64(f1)*uint64(g6) + uint64(f2)*uint64(g5) + uint64(f3)*uint64(g4) + uint64(f4)*uint64(g3) + uint64(f5)*uint64(g2) + uint64(f6)*uint64(g1) + uint64(f7)*uint64(g0) + uint64(f8)*uint64(x9) + uint64(f9)*uint64(x8)
	h8 := uint64(f0)*uint64(g8) + uint64(t1)*uint64(g7) + uint64(f2)*uint64(g6) + uint64(t3)*uint64(g5) + uint64(f4)*uint64(g4) + uint64(t5)*uint64(g3) + uint64(f6)*uint64(g2) + uint64(t7)*uint64(g1) + uint64(f8)*uint64(g0) + uint64(t9)*uint64(x9)
	h9 := uint64(f0)*uint64(g9) + uint64(f1)*uint64(g8) + uint64(f2)*uint64(g7) + uint64(f3)*uint64(g6) + uint64(f4)*uint64(g5) + uint64(f5)*uint64(g4) + uint64(f6)*uint64(g3) + uint64(f7)*uint64(g2) + uint64(f8)*uint64(g1) + uint64(f9)*uint64(g0)
	r[0] = uint32(h0) & (1<<26 - 1)
	h1 += h0 >> 26
	r[1] = uint32(h1) & (1<<25 - 1)
	h2 += h1 >> 25
	r[2] = uint32(h2) & (1<<26 - 1)
	h3 += h2 >> 26
	r[3] = uint32(h3) & (1<<25 - 1)
	h4 += h3 >> 25
	r[4] = uint32(h4) & (1<<26 - 1)
	h5 += h4 >> 26
	r[5] = uint32(h5) & (1<<25 - 1)
	h6 += h5 >> 25
	r[6] = uint32(h6) & (1<<26 - 1)
	h7 += h6 >> 26
	r[7] = uint32(h7) & (1<<25 - 1)
	h8 += h7 >> 25
	r[8] = uint32(h8) & (1<<26 - 1)
	h9 += h8 >> 26
	r[9] = uint32(h9) & (1<<25 - 1)
	c := 19*(h9>>25) + uint64(r[0])
	r[0] = uint32(c) & (1<<26 - 1)
	r[1] += uint32(c >> 26)
}

func (r *fe10) square(f *fe10) {
	f0 := f[0]
	f1 := f[1]
	f2 := f[2]
	f3 := f[3]
	f4 := f[4]
	f5 := f[5]
	f6 := f[6]
	f7 := f[7]
	f8 := f[8]
	f9 := f[9]
	t0 := 2 * f0
	t1 := 2 * f1
	t2 := 2 * f2
	t3 := 2 * f3
	t4 := 2 * f4
	t5 := 2 * f5
	t6 := 2 * f6
	t7 := 2 * f7
	t8 := 2 * f8
	t9 := 2 * f9
	x5 := 19 * f5
	x6 := 19 * f6
	x7 := 19 * f7
	x8 := 19 * f8
	x9 := 19 * f9
	h0 := uint64(f0)*uint64(f0) + uint64(t2)*uint64(x8) + uint64(t4)*uint64(x6) + uint64(t5)*uint64(x5) + 2*(uint64(t1)*uint64(x9)+uint64(t3)*uint64(x7))
	h1 := uint64(t0)*uint64(f1) + uint64(t2)*uint64(x9) + uint64(t3)*uint64(x8) + uint64(t4)*uint64(x7) + uint64(t5)*uint64(x6)
	h2 := uint64(t0)*uint64(f2) + uint64(t1)*uint64(f1) + uint64(t4)*uint64(x8) + uint64(f6)*uint64(x6) + 2*(uint64(t3)*uint64(x9)+uint64(t5)*uint64(x7))
	h3 := uint64(t0)*uint64(f3) + uint64(t1)*uint64(f2) + uint64(t4)*uint64(x9) + uint64(t5)*uint64(x8) + uint64(t6)*uint64(x7)
	h4 := uint64(t0)*uint64(f4) + uint64(f2)*uint64(f2) + uint64(t6)*uint64(x8) + uint64(t7)*uint64(x7) + 2*(uint64(t1)*uint64(f3)+uint64(t5)*uint64(x9))
	h5 := uint64(t0)*uint64(f5) + uint64(t1)*uint64(f4) + uint64(t2)*uint64(f3) + uint64(t6)*uint64(x9) + uint64(t7)*uint64(x8)
	h6 := uint64(t0)*uint64(f6) + uint64(t2)*uint64(f4) + uint64(t3)*uint64(f3) + uint64(f8)*uint64(x8) + 2*(uint64(t1)*uint64(f5)+uint64(t7)*uint64(x9))
	h7 := uint64(t0)*uint64(f7) + uint64(t1)*uint64(f6) + uint64(t2)*uint64(f5) + uint64(t3)*uint64(f4) + uint64(t8)*uint64(x9)
	h8 := uint64(t0)*uint64(f8) + uint64(t2)*uint64(f6) + uint64(f4)*uint64(f4) + uint64(t9)*uint64(x9) + 2*(uint64(t1)*uint64(f7)+uint64(t3)*uint64(f5))
	h9 := uint64(t0)*uint64(f9) + uint64(t1)*uint64(f8) + uint64(t2)*uint64(f7) + uint64(t3)*uint64(f6) + uint64(t4)*uint64(f5)
	r[0] = uint32(h0) & (1<<26 - 1)
	h1 += h0 >> 26
	r[1] = uint32(h1) & (1<<25 - 1)
	h2 += h1 >> 25
	r[2] = uint32(h2) & (1<<26 - 1)
	h3 += h2 >> 26
	r[3] = uint32(h3) & (1<<25 - 1)
	h4 += h3 >> 25
	r[4] = uint32(h4) & (1<<26 - 1)
	h5 += h4 >> 26
	r[5] = uint32(h5) & (1<<25 - 1)
	h6 += h5 >> 25
	r[6] = uint32(h6) & (1<<26 - 1)
	h7 += h6 >> 26
	r[7] = uint32(h7) & (1<<25 - 1)
	h8 += h7 >> 25
	r[8] = uint32(h8) & (1<<26 - 1)
	h9 += h8 >> 26
	r[9] = uint32(h9) & (1<<25 - 1)
	c := 19*(h9>>25) + uint64(r[0])
	r[0] = uint32(c) & (1<<26 - 1)
	r[1] += uint32(c >> 26)
}

func (r *fe10) squareN(f *fe10, n int) {
	r.square(f)
	for ; n > 1; n-- {
		r.square(r)
	}
}

// invert sets r = f^(p-2).
func (r *fe10) invert(f *fe10) {
	var z2, z9, z11, a, b, c, t fe10
	z2.square(f)
	t.squareN(&z2, 2)
	z9.mul(&t, f)
	z11.mul(&z9, &z2)
	t.square(&z11)
	a.mul(&t, &z9) // 2^5 - 1
	t.squareN(&a, 5)
	a.mul(&t, &a) // 2^10 - 1
	t.squareN(&a, 10)
	b.mul(&t, &a) // 2^20 - 1
	t.squareN(&b, 20)
	b.mul(&t, &b) // 2^40 - 1
	t.squareN(&b, 10)
	a.mul(&t, &a) // 2^50 - 1
	t.squareN(&a, 50)
	b.mul(&t, &a) // 2^100 - 1
	t.squareN(&b, 100)
	c.mul(&t, &b) // 2^200 - 1
	t.squareN(&c, 50)
	a.mul(&t, &a) // 2^250 - 1
	t.squareN(&a, 5)
	r.mul(&t, &z11)
}

func (r *fe10) setBytes(b []byte) {
	_ = b[31]
	var acc uint64
	bits, i := 0, 0
	for k := range r {
		n := 26 - k&1
		for bits < n {
			acc |= uint64(b[i]) << bits
			bits += 8
			i++
		}
		r[k] = uint32(acc) & (1<<n - 1) // the top bit of b is ignored
		acc >>= n
		bits -= n
	}
}

func (r *fe10) bytes(b []byte) {
	t := *r
	carry := func() {
		for k := range t {
			n := 26 - k&1
			c := t[k] >> n
			t[k] &= 1<<n - 1
			if k < 9 {
				t[k+1] += c
			} else {
				t[0] += 19 * c
			}
		}
	}
	carry()
	carry()
	// t is below 2^255 + 2^10 now; add 19 and see whether it passes 2^255
	c := uint32(19)
	for k := range t {
		c = (t[k] + c) >> (26 - k&1)
	}
	t[0] += 19 * c
	c = 0
	for k := range t {
		n := 26 - k&1
		t[k] += c
		c = t[k] >> n
		t[k] &= 1<<n - 1
	}
	var acc uint64
	bits, i := 0, 0
	for k := range t {
		acc |= uint64(t[k]) << bits
		bits += 26 - k&1
		for bits >= 8 {
			b[i] = byte(acc)
			acc >>= 8
			bits -= 8
			i++
		}
	}
	b[31] = byte(acc)
}

func x25519ScalarMult(dst, scalar, point []byte) {
	var e [32]byte
	copy(e[:], scalar)
	e[0] &= 248
	e[31] &= 127
	e[31] |= 64

	var x1, x2, z2, x3, z3, a, b fe10
	x1.setBytes(point)
	x2[0] = 1
	x3 = x1
	z3[0] = 1
	swap := uint32(0)
	for pos := 254; pos >= 0; pos-- {
		bit := uint32(e[pos/8]>>(pos&7)) & 1
		swap ^= bit
		x2.swap(&x3, swap)
		z2.swap(&z3, swap)
		swap = bit

		a.sub(&x3, &z3)
		b.sub(&x2, &z2)
		x2.add(&x2, &z2)
		z2.add(&x3, &z3)
		z3.mul(&a, &x2)
		z2.mul(&z2, &b)
		a.square(&b)
		b.square(&x2)
		x3.add(&z3, &z2)
		z2.sub(&z3, &z2)
		x2.mul(&b, &a)
		b.sub(&b, &a)
		z2.square(&z2)
		z3.mul121666(&b)
		x3.square(&x3)
		a.add(&a, &z3)
		z3.mul(&x1, &z2)
		z2.mul(&b, &a)
	}
	x2.swap(&x3, swap)
	z2.swap(&z3, swap)
	z2.invert(&z2)
	x2.mul(&x2, &z2)
	x2.bytes(dst)
}
