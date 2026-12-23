// link: two TUN devices joined by a delay line. usage: link <netns> <one-way ms> <loss %> <Mbit/s>
package main

import (
	"io"
	"log"
	"math"
	"math/rand/v2"
	"os"
	"os/exec"
	"strconv"
	"syscall"
	"time"
	"unsafe"
)

func tun(name string) *os.File {
	fd, err := syscall.Open("/dev/net/tun", syscall.O_RDWR, 0)
	if err != nil {
		log.Fatal(err)
	}
	var ifr [40]byte
	copy(ifr[:], name)
	*(*uint16)(unsafe.Pointer(&ifr[16])) = 0x1001 // TUN|NO_PI
	if _, _, e := syscall.Syscall(syscall.SYS_IOCTL, uintptr(fd), 0x400454ca, uintptr(unsafe.Pointer(&ifr))); e != 0 {
		log.Fatal(e)
	}
	syscall.SetNonblock(fd, true)
	return os.NewFile(uintptr(fd), name)
}
func run(a ...string) {
	if o, err := exec.Command(a[0], a[1:]...).CombinedOutput(); err != nil {
		log.Fatal(a, string(o))
	}
}

type pkt struct {
	at time.Time
	b  []byte
}

// QUEUE_MS: depth of the bottleneck's queue; UP_MBIT: rate from the client; VARY=1: the rate
// moves between 40 and 100 % every half second and packets are held for 0-15 ms, like a cell
var queue = time.Duration(num("QUEUE_MS", 300)) * time.Millisecond

func num(k string, d float64) float64 {
	if v, err := strconv.ParseFloat(os.Getenv(k), 64); err == nil {
		return v
	}
	return d
}

// the same 24 s over and over (from the start of the program), so that every run meets the same link
func slotRand(seed uint64, now time.Time) float64 {
	return rand.New(rand.NewPCG(seed, uint64(now.Sub(began)/(500*time.Millisecond))%48)).Float64()
}

var started = time.Now()
var began = started.Add(-time.Duration(num("PHASE", 0) * 1e9))

func pipe(from io.Reader, to *os.File, seen func([]byte), d time.Duration, loss float64, rate float64) {
	ch := make(chan pkt, 40000)
	go func() {
		for p := range ch {
			time.Sleep(time.Until(p.at))
			if seen != nil {
				seen(p.b)
			}
			to.Write(p.b)
		}
	}()
	var free, last, slot time.Time
	began, jump := time.Now(), num("JUMP_S", 0)
	vary, base := num("VARY", 0) != 0, rate
	vlow, wander := num("VLOW", 0.4), time.Duration(0)
	for {
		b := make([]byte, 1600)
		n, err := from.Read(b)
		if err != nil {
			log.Fatal(err)
		}
		if rand.Float64()*100 < loss {
			continue
		}
		now := time.Now()
		if g := num("GAP", 0); g > 0 && now.Sub(started) > 6*time.Second && math.Mod(now.Sub(began).Seconds(), 17) < g {
			continue // a handover: nothing passes for GAP seconds, every 17 s
		}
		if vary && now.Sub(slot) > 500*time.Millisecond {
			slot, rate = now, base*(vlow+(1-vlow)*slotRand(7, now))
			wander = time.Duration(num("WANDER", 0) * slotRand(9, now) * 1e6) // the cell takes longer at times
		}
		if free.Before(now) {
			free = now
		}
		free = free.Add(time.Duration(float64(n*8) / rate * 1000))
		if free.Sub(now) > queue {
			free = free.Add(-time.Duration(float64(n*8) / rate * 1000))
			continue
		}
		at := free.Add(d + wander)
		if jump > 0 && now.Sub(began) > time.Duration(jump*1e9) {
			at = at.Add(time.Duration(num("JUMP_MS", 60) * 1e6)) // the way has become longer
			rate = base * num("RATE2", 1)                        // or the link faster
		}
		if vary { // delivered in order, in 5 ms steps with some retries
			at = at.Truncate(5 * time.Millisecond).Add(5 * time.Millisecond)
			if rand.IntN(20) == 0 {
				at = at.Add(8 * time.Millisecond)
			}
			if at.Before(last) {
				at = last
			}
			last = at
		}
		select {
		case ch <- pkt{at, b[:n]}:
		default:
		}
	}
}
func main() {
	ns := os.Args[1]
	ms, _ := strconv.ParseFloat(os.Args[2], 64)
	loss, _ := strconv.ParseFloat(os.Args[3], 64)
	rate, _ := strconv.ParseFloat(os.Args[4], 64)
	a, b := tun("tc0"), tun("ts0")
	exec.Command("ip", "netns", "add", ns).Run()
	run("ip", "link", "set", "ts0", "netns", ns)
	run("ip", "addr", "add", "10.99.0.1/24", "dev", "tc0")
	run("ip", "link", "set", "tc0", "up")
	run("ip", "-n", ns, "addr", "add", "10.99.0.2/24", "dev", "ts0")
	run("ip", "-n", ns, "link", "set", "ts0", "up")
	run("ip", "-n", ns, "link", "set", "lo", "up")
	d := time.Duration(ms * float64(time.Millisecond))
	if os.Getenv("DELACK") != "" {
		da := newDelack(a)
		go pipe(da, b, nil, d, loss, num("UP_MBIT", rate))
		pipe(b, a, da.down, d, loss, rate)
	}
	go pipe(a, b, nil, d, loss, num("UP_MBIT", rate))
	pipe(b, a, nil, d, loss, rate)
}
