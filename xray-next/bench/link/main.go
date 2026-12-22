// link: two TUN devices joined by a delay line. usage: link <netns> <one-way ms> <loss %> <Mbit/s>
package main

import (
	"log"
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

func pipe(from, to *os.File, d time.Duration, loss float64, rate float64) {
	ch := make(chan pkt, 4000)
	go func() {
		for p := range ch {
			time.Sleep(time.Until(p.at))
			to.Write(p.b)
		}
	}()
	var free time.Time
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
		if free.Before(now) {
			free = now
		}
		free = free.Add(time.Duration(float64(n*8) / rate * 1000))
		if free.Sub(now) > 300*time.Millisecond {
			free = free.Add(-time.Duration(float64(n*8) / rate * 1000))
			continue
		}
		select {
		case ch <- pkt{free.Add(d), b[:n]}:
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
	go pipe(a, b, d, loss, rate)
	pipe(b, a, d, loss, rate)
}
