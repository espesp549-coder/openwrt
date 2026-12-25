// P-256 multiplication for 32-bit CPUs.

package fiat

// p256Mul is out = a*b/2^256 mod p with 32-bit words, one word of b at a time.
// The lowest word m of the sum is cancelled by adding m*p, which takes no
// multiplication: p = 2^256 - 2^224 + 2^192 + 2^96 - 1.
func p256Mul(out, x, y *p256MontgomeryDomainFieldElement) {
	a0 := uint32(x[0])
	a1 := uint32(x[0] >> 32)
	a2 := uint32(x[1])
	a3 := uint32(x[1] >> 32)
	a4 := uint32(x[2])
	a5 := uint32(x[2] >> 32)
	a6 := uint32(x[3])
	a7 := uint32(x[3] >> 32)
	var t0, t1, t2, t3, t4, t5, t6, t7, t8 uint32
	for i := 0; i < 8; i++ {
		b := uint32(y[i>>1] >> (32 * uint(i&1)))
		s := uint64(a0)*uint64(b) + uint64(t0)
		m := uint32(s)
		s = uint64(a1)*uint64(b) + uint64(t1) + s>>32
		t1 = uint32(s)
		s = uint64(a2)*uint64(b) + uint64(t2) + s>>32
		t2 = uint32(s)
		s = uint64(a3)*uint64(b) + uint64(t3) + s>>32
		t3 = uint32(s)
		s = uint64(a4)*uint64(b) + uint64(t4) + s>>32
		t4 = uint32(s)
		s = uint64(a5)*uint64(b) + uint64(t5) + s>>32
		t5 = uint32(s)
		s = uint64(a6)*uint64(b) + uint64(t6) + s>>32
		t6 = uint32(s)
		s = uint64(a7)*uint64(b) + uint64(t7) + s>>32
		t7 = uint32(s)
		s = uint64(t8) + s>>32
		t8 = uint32(s)
		t9 := uint32(s >> 32)

		mm := uint64(m)<<32 - uint64(m)
		t0, t1 = t1, t2
		s = uint64(t3) + uint64(m)
		t2 = uint32(s)
		s = uint64(t4) + s>>32
		t3 = uint32(s)
		s = uint64(t5) + s>>32
		t4 = uint32(s)
		s = uint64(t6) + uint64(m) + s>>32
		t5 = uint32(s)
		s = uint64(t7) + uint64(uint32(mm)) + s>>32
		t6 = uint32(s)
		s = uint64(t8) + mm>>32 + s>>32
		t7 = uint32(s)
		t8 = t9 + uint32(s>>32)
	}
	// subtract p unless that is negative
	s := uint64(t0) - 0xffffffff
	u0 := uint32(s)
	s = uint64(t1) - 0xffffffff - (s >> 63)
	u1 := uint32(s)
	s = uint64(t2) - 0xffffffff - (s >> 63)
	u2 := uint32(s)
	s = uint64(t3) - 0x0 - (s >> 63)
	u3 := uint32(s)
	s = uint64(t4) - 0x0 - (s >> 63)
	u4 := uint32(s)
	s = uint64(t5) - 0x0 - (s >> 63)
	u5 := uint32(s)
	s = uint64(t6) - 0x1 - (s >> 63)
	u6 := uint32(s)
	s = uint64(t7) - 0xffffffff - (s >> 63)
	u7 := uint32(s)
	s = uint64(t8) - (s >> 63)
	k := -uint32(s >> 63) // all ones: keep t
	out[0] = uint64(u0^k&(t0^u0)) | uint64(u1^k&(t1^u1))<<32
	out[1] = uint64(u2^k&(t2^u2)) | uint64(u3^k&(t3^u3))<<32
	out[2] = uint64(u4^k&(t4^u4)) | uint64(u5^k&(t5^u5))<<32
	out[3] = uint64(u6^k&(t6^u6)) | uint64(u7^k&(t7^u7))<<32
}

func p256Square(out, x *p256MontgomeryDomainFieldElement) { p256Mul(out, x, x) }
