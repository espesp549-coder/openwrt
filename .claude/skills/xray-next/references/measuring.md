# Measuring without fooling yourself

- Noise is large: the same binary gave 0 to 7 s of reel stalls between runs. Six runs or more per variant, in
  the same batch, randomised phases and seeds; report the spread. Run an A/A (same binary twice) when a
  difference is small.
- One measuring job at a time. At most 18 light runs together; watch `uptime`; a starved host gives false
  results (TLS numbers suffered from it once).
- `qemu-arm` (user mode) returns 4 bytes of `TCP_INFO`, RTT 0: the governor never starts. Use native amd64
  builds for logic, `bench/vm` (ARM 3.16 kernel) for anything the old kernel changes.
- The server's congestion control decides a lot. Use cubic on the server side for client changes (bbr hides
  the queue); if `sysctl` is refused in the namespace it silently stays bbr: set it outside too, and restore
  the sandbox (`bbr`) at the end.
- Never leave `CC` exported in a shell that builds with cgo: cgo reads it as the C compiler.
- Requests in benches must be realistic (hundreds of bytes); reels must vary the link (`VARY`, `WANDER`),
  include loss (`LOSS`) and another device (`BG`).
- Held ACKs (the panel's "TCP boost") need `bench/vm/holdacks.py`: the VM kernel does not hold them itself.
- Stop only the processes you started; leave no namespaces, taps or VMs behind.
