package poly1305

import "encoding/binary"

type mac struct{ macGeneric }

func (h *mac) Write(p []byte) (int, error) {
	nn := len(p)
	if h.offset > 0 {
		n := copy(h.buffer[h.offset:], p)
		if h.offset+n < TagSize {
			h.offset += n
			return nn, nil
		}
		p = p[n:]
		h.offset = 0
		update32(&h.macState, h.buffer[:])
	}
	if n := len(p) - (len(p) % TagSize); n > 0 {
		update32(&h.macState, p[:n])
		p = p[n:]
	}
	if len(p) > 0 {
		h.offset += copy(h.buffer[h.offset:], p)
	}
	return nn, nil
}

func (h *mac) Sum(out *[16]byte) {
	state := h.macState
	if h.offset > 0 {
		update32(&state, h.buffer[:h.offset])
	}
	finalize(out, &state.h, &state.s)
}

// update32 is updateGeneric with 32-bit limbs: a 32-bit CPU has no 64x64-bit
// multiplication, so the generic one spends its time in bits.Mul64. r is
// clamped (below 2^28, r1..r3 multiples of 4), so no sum overflows 64 bits
// and 2^130 = 5 turns r into s = r + r/4.
func update32(state *macState, msg []byte) {
	h0, h1 := uint32(state.h[0]), uint32(state.h[0]>>32)
	h2, h3 := uint32(state.h[1]), uint32(state.h[1]>>32)
	h4 := uint32(state.h[2])
	r0, r1 := uint32(state.r[0]), uint32(state.r[0]>>32)
	r2, r3 := uint32(state.r[1]), uint32(state.r[1]>>32)
	s1, s2, s3 := r1+r1>>2, r2+r2>>2, r3+r3>>2

	for len(msg) > 0 {
		hibit := uint32(1)
		var last [TagSize]byte
		b := msg
		if len(msg) >= TagSize {
			msg = msg[TagSize:]
		} else {
			copy(last[:], msg)
			last[len(msg)] = 1
			b, msg, hibit = last[:], nil, 0
		}
		b = b[:TagSize]

		d := uint64(h0) + uint64(binary.LittleEndian.Uint32(b[0:]))
		h0 = uint32(d)
		d = uint64(h1) + d>>32 + uint64(binary.LittleEndian.Uint32(b[4:]))
		h1 = uint32(d)
		d = uint64(h2) + d>>32 + uint64(binary.LittleEndian.Uint32(b[8:]))
		h2 = uint32(d)
		d = uint64(h3) + d>>32 + uint64(binary.LittleEndian.Uint32(b[12:]))
		h3 = uint32(d)
		h4 += uint32(d>>32) + hibit

		d0 := uint64(h0)*uint64(r0) + uint64(h1)*uint64(s3) + uint64(h2)*uint64(s2) + uint64(h3)*uint64(s1)
		d1 := uint64(h0)*uint64(r1) + uint64(h1)*uint64(r0) + uint64(h2)*uint64(s3) + uint64(h3)*uint64(s2) + uint64(h4*s1)
		d2 := uint64(h0)*uint64(r2) + uint64(h1)*uint64(r1) + uint64(h2)*uint64(r0) + uint64(h3)*uint64(s3) + uint64(h4*s2)
		d3 := uint64(h0)*uint64(r3) + uint64(h1)*uint64(r2) + uint64(h2)*uint64(r1) + uint64(h3)*uint64(r0) + uint64(h4*s3)
		h4 *= r0

		h0 = uint32(d0)
		d1 += d0 >> 32
		h1 = uint32(d1)
		d2 += d1 >> 32
		h2 = uint32(d2)
		d3 += d2 >> 32
		h3 = uint32(d3)
		h4 += uint32(d3 >> 32)

		c := uint64(h4>>2) + uint64(h4&^3)
		h4 &= 3
		c += uint64(h0)
		h0 = uint32(c)
		c = c>>32 + uint64(h1)
		h1 = uint32(c)
		c = c>>32 + uint64(h2)
		h2 = uint32(c)
		c = c>>32 + uint64(h3)
		h3 = uint32(c)
		h4 += uint32(c >> 32)
	}

	state.h[0] = uint64(h0) | uint64(h1)<<32
	state.h[1] = uint64(h2) | uint64(h3)<<32
	state.h[2] = uint64(h4)
}
