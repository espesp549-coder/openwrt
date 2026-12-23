package main

import (
	"encoding/binary"
	"io"
	"log"
	"os"
	"sync"
	"time"
)

// delack imitates tcp_delack_seg of Qualcomm's kernels on the client's side: a plain ACK waits until SEG full
// segments are there, a segment below the MSS has come (tail of a burst, the reader empties the socket), or ACK_MS.
// DELACK=panel: as the panel switches it (on after two seconds above 3 MB/s, off after two below 1 MB/s),
// DELACK=on: always. ACKs with options (SACK) and the first 16 of a connection are never held.
type delack struct {
	mu    sync.Mutex
	flows map[uint16]*ackFlow
	out   chan []byte
	on    bool
	bytes float64
}

type ackFlow struct {
	n     int
	sent  uint32 // last ACK that left
	small uint32 // end of the last short segment
	has   bool
	held  []byte
	since time.Time
}

func parse(b []byte) (ok bool, sport, dport uint16, seq, ack uint32, flags byte, hdr, payload int) {
	if len(b) < 40 || b[0]>>4 != 4 || b[9] != 6 {
		return
	}
	ih := int(b[0]&15) * 4
	t := b[ih:]
	hdr = int(t[12]>>4) * 4
	return true, binary.BigEndian.Uint16(t), binary.BigEndian.Uint16(t[2:]), binary.BigEndian.Uint32(t[4:]),
		binary.BigEndian.Uint32(t[8:]), t[13], hdr, int(binary.BigEndian.Uint16(b[2:])) - ih - hdr
}

func newDelack(from *os.File) *delack {
	d := &delack{flows: map[uint16]*ackFlow{}, out: make(chan []byte, 10000), on: os.Getenv("DELACK") == "on"}
	seg, wait := uint32(num("SEG", 60)*1448), time.Duration(num("ACK_MS", 40))*time.Millisecond
	hiRate, loRate, needHi, needLo := num("ACK_HI", 3e6), num("ACK_LO", 1e6), num("ACK_HIN", 2), num("ACK_LON", 2)
	go func() {
		for {
			b := make([]byte, 1600)
			n, err := from.Read(b)
			if err != nil {
				log.Fatal(err)
			}
			b = b[:n]
			ok, sport, _, _, ack, flags, hdr, payload := parse(b)
			if !ok {
				d.out <- b
				continue
			}
			d.mu.Lock()
			d.bytes += float64(n)
			f := d.flows[sport]
			if f == nil || flags&2 != 0 {
				f = &ackFlow{sent: ack}
				d.flows[sport] = f
			}
			f.n++
			plain := flags == 0x10 && payload == 0 && hdr == 20 && f.n > 16 && int32(ack-f.sent) > 0
			short := f.has && int32(ack-f.small) >= 0
			if !d.on || !plain || short || ack-f.sent >= seg {
				if short {
					f.has = false
				}
				f.sent, f.held = ack, nil
				d.mu.Unlock()
				d.out <- b
				continue
			}
			if f.held == nil {
				f.since = time.Now()
			}
			f.held = b
			d.mu.Unlock()
		}
	}()
	go func() {
		sec, hi, lo := time.Now(), 0.0, 0.0
		for {
			time.Sleep(4 * time.Millisecond) // a jiffy
			d.mu.Lock()
			for _, f := range d.flows {
				if f.held != nil && time.Since(f.since) >= wait {
					_, _, _, _, ack, _, _, _ := parse(f.held)
					f.sent = ack
					d.out <- f.held
					f.held = nil
				}
			}
			if el := time.Since(sec).Seconds(); el >= 1 && os.Getenv("DELACK") == "panel" {
				r := d.bytes / el
				sec, d.bytes = time.Now(), 0
				switch {
				case r >= hiRate:
					hi, lo = hi+1, 0
				case r <= loRate:
					hi, lo = 0, lo+1
				default:
					hi, lo = 0, 0
				}
				if was := d.on; hi >= needHi && !was || lo >= needLo && was {
					d.on = !was
					log.Print("delack ", d.on, " at ", int(r))
				}
			}
			d.mu.Unlock()
		}
	}()
	return d
}

func (d *delack) Read(b []byte) (int, error) { return copy(b, <-d.out), nil }

// down sees what goes to the client.
func (d *delack) down(b []byte) {
	ok, _, dport, seq, _, _, _, payload := parse(b)
	if !ok {
		return
	}
	d.mu.Lock()
	d.bytes += float64(len(b))
	if f := d.flows[dport]; f != nil && payload > 0 && payload < 1400 {
		f.small, f.has = seq+uint32(payload), true
	}
	d.mu.Unlock()
}

var _ io.Reader = (*delack)(nil)
