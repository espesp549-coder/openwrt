// load serve <addr> | page <addr> <pages> <gap ms> | bulk <addr> <conns> <up> <down>
package main

import (
	"bytes"
	"crypto/sha256"
	"encoding/binary"
	"fmt"
	"io"
	"log"
	"math/rand/v2"
	"net"
	"os"
	"slices"
	"strconv"
	"sync"
	"sync/atomic"
	"time"
)

var blob = func() []byte {
	b := make([]byte, 1<<20)
	r := rand.New(rand.NewPCG(1, 2))
	for i := range b {
		b[i] = byte(r.Uint32())
	}
	return b
}()

type gen struct{ pos, left int64 }

func (g *gen) Read(p []byte) (int, error) {
	if g.left == 0 {
		return 0, io.EOF
	}
	o := g.pos % (1<<20 - 7)
	n := copy(p[:min(int64(len(p)), g.left)], blob[o:1<<20-7])
	g.pos += int64(n)
	g.left -= int64(n)
	return n, nil
}
func sum(n, seed int64) []byte { h := sha256.New(); io.Copy(h, &gen{seed, n}); return h.Sum(nil) }

func serve(addr string) {
	l, err := net.Listen("tcp", addr)
	if err != nil {
		log.Fatal(err)
	}
	for {
		c, err := l.Accept()
		if err != nil {
			log.Fatal(err)
		}
		go func() {
			defer c.Close()
			var q [24]byte
			if _, err := io.ReadFull(c, q[:]); err != nil {
				return
			}
			up, down, seed := int64(binary.BigEndian.Uint64(q[:])), int64(binary.BigEndian.Uint64(q[8:])), int64(binary.BigEndian.Uint64(q[16:]))
			h := sha256.New()
			if _, err := io.CopyN(h, c, up); err != nil {
				return
			}
			c.Write(h.Sum(nil))
			io.Copy(c, struct{ io.Reader }{&gen{seed, down}})
		}()
	}
}

func fetch(addr string, up, down int64) (first, total time.Duration, err error) {
	t := time.Now()
	c, err := net.Dial("tcp", addr)
	if err != nil {
		return
	}
	defer c.Close()
	c.SetDeadline(t.Add(50 * time.Second))
	seed := rand.Int64N(1 << 30)
	var q [24]byte
	binary.BigEndian.PutUint64(q[:], uint64(up))
	binary.BigEndian.PutUint64(q[8:], uint64(down))
	binary.BigEndian.PutUint64(q[16:], uint64(seed))
	head := q[:]
	if os.Getenv("SOCKS") != "" { // the first bytes travel together with the SOCKS request
		c.Write([]byte{5, 1, 0})
		var r [2]byte
		if _, err = io.ReadFull(c, r[:]); err != nil {
			return
		}
		head = append([]byte{5, 1, 0, 1, 127, 0, 0, 1, 9000 >> 8, 9000 & 255}, q[:]...)
	}
	go func() { c.Write(head); io.Copy(c, struct{ io.Reader }{&gen{seed, up}}) }()
	if os.Getenv("SOCKS") != "" {
		var r [10]byte
		if _, err = io.ReadFull(c, r[:]); err != nil {
			return
		}
	}
	var s [32]byte
	if _, err = io.ReadFull(c, s[:]); err != nil {
		return
	}
	first = time.Since(t)
	if !bytes.Equal(s[:], sum(up, seed)) {
		return 0, 0, fmt.Errorf("UPLOAD CORRUPT")
	}
	h := sha256.New()
	n, err := io.CopyN(h, c, down)
	if err != nil {
		return
	}
	if n != down || !bytes.Equal(h.Sum(nil), sum(down, seed)) {
		return 0, 0, fmt.Errorf("DOWNLOAD CORRUPT %d/%d", n, down)
	}
	return first, time.Since(t), nil
}

func pct(name string, d []time.Duration) {
	if len(d) == 0 {
		return
	}
	slices.Sort(d)
	f := func(p float64) int64 { return d[int(p*float64(len(d)-1))].Milliseconds() }
	fmt.Printf("%s n=%d p50=%d p90=%d p99=%d max=%d ms\n", name, len(d), f(.5), f(.9), f(.99), f(1))
}

func page(addr string, pages, gap int) {
	var mu sync.Mutex
	var firsts, loads []time.Duration
	var bad atomic.Int32
	get := func(n int64) {
		f, _, err := fetch(addr, 300, n)
		if err != nil {
			bad.Add(1)
			fmt.Println("ERR", err)
			return
		}
		mu.Lock()
		firsts = append(firsts, f)
		mu.Unlock()
	}
	for range pages {
		t := time.Now()
		get(40000)
		var wg sync.WaitGroup
		for i := range 6 {
			wg.Add(1)
			go func() {
				defer wg.Done()
				time.Sleep(time.Duration(i*20) * time.Millisecond)
				for range 3 {
					get(8000 + rand.Int64N(30000))
				}
			}()
		}
		wg.Wait()
		loads = append(loads, time.Since(t))
		time.Sleep(time.Duration(gap) * time.Millisecond)
	}
	pct("first-byte", firsts)
	pct("page-load", loads)
	fmt.Println("errors", bad.Load())
}

func bulk(addr string, conns int, up, down int64) {
	var wg sync.WaitGroup
	var bad atomic.Int32
	t := time.Now()
	for range conns {
		wg.Add(1)
		go func() {
			defer wg.Done()
			if _, _, err := fetch(addr, up, down); err != nil {
				bad.Add(1)
				fmt.Println("ERR", err)
			}
		}()
	}
	wg.Wait()
	el := time.Since(t).Seconds()
	fmt.Printf("bulk conns=%d up=%d down=%d %.2fs %.1f MB/s errors %d\n", conns, up, down, el, float64(conns)*float64(up+down)/1e6/el, bad.Load())
}

func main() {
	a := os.Args
	n := func(i int) int {
		v, err := strconv.Atoi(a[i])
		if err != nil {
			log.Fatal(err)
		}
		return v
	}
	switch a[1] {
	case "serve":
		serve(a[2])
	case "page":
		page(a[2], n(3), n(4))
	case "bulk":
		bulk(a[2], n(3), int64(n(4)), int64(n(5)))
	}
}
