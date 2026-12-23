# Handoff: xray-next (Xray-core v1.250803.0 for a Netgear Nighthawk M1)

Target: single-core ARMv7, no AES instructions, kernel 3.18, GOMAXPROCS=1. Goals: least CPU, fast browsing,
low ping during transfers. The transports that matter most: VLESS + httpupgrade and VLESS TCP, no TLS.

## Contents
| File | What |
|---|---|
| `1-xray-mod.patch` | The owner's modified core against the official v1.250803.0. Do not edit. |
| `2-warm.patch` | Everything added since, applies on top of 1. Includes unit tests. |
| `overlay/` | Replacements for Go's own files: 32-bit Poly1305, X25519, P-256; sysmon wakes every 1 ms, not 20 us |
| `build.sh` | Downloads the official source, applies both patches and the overlay, builds `./xray`. `./build.sh test` runs the tests first |
| `README.md` | Description, measurements, all switches (Arabic) |
| `REPORT.md` | Full report of all the work, in Arabic: goals, features, defects found and fixed, numbers, limits |
| `UI-GUIDE.md` | For whoever builds the panel: every change explained, all switches, the statistics file (Arabic) |
| `bench/` | The simulators and measuring scripts |
| `docs/` | Four Arabic files that hold everything: project and device, all changes, measurements and defects, build/run/panel |
| `tools/` | `verify.sh` (all checks against the original, one report), `devtree.sh` (working tree), `device-check.sh` (for the router), `known-races.txt` |

Build with `build.sh`. A plain `go build` misses the overlay (and `GODEBUG=goindex=0` is needed, or go ignores it).
Go 1.24.7. The result must have sha256 `ab2b5fecedbd3c71d51b7f96cef5e815e4c7d5de274ee8428d7d83775f88c8a2`.

## What 2-warm.patch adds
| Feature | Where | Switch |
|---|---|---|
| Connections opened ahead of need, replacement for a slow dial | `proxy/vless/outbound/warm.go` | `XRAY_PREWARM=0`, `XRAY_HEDGE_MS=0` |
| Ping governor: keeps only rate x (RTT + reserve) in flight | `proxy/vless/outbound/pace.go` | `XRAY_LOWPING=off`, `XRAY_LOWPING_MS` |
| Limit asked before each upload round | `common/zsplice/copy_linux.go` (`CopyLimited`), `proxy/uplink` (`Pace`) | same |
| ws/TLS download by one goroutine without a pipe | `proxy/vless/outbound/splice_linux.go` (`runDirect`) | `XRAY_DIRECT_COPY=off` |
| Acknowledgements asked for after each read while the kernel holds them back (`tcp_delack_seg`) | `proxy/vless/outbound/ack_linux.go` | `XRAY_QUICKACK=off` (`on`: every kernel) |
| ChaCha20 first with the Chrome fingerprint | `transport/internet/tls/chacha.go` | `XRAY_CHACHA_FIRST=off` |
| Server address (domain servers, VLESS only) remembered (64 names, least recently used goes first); one that fails is forgotten and looked up again | `transport/internet/ipcache.go`, marked by `proxy/vless/outbound/server_dialer.go` | `XRAY_SERVER_CACHE=off` |
| DNS lookups share a mux connection (256 on each; a full one counts as full, so the next lookup opens another), kept about a minute; a silent one is replaced after 3 s | `common/mux` | `XRAY_DNS_FULL=off` (the full check only) |
| Dead connection found in ~13 s while data moves (keepalive 4/3/3 + TCP_USER_TIMEOUT), back to the dialer's 45 s after 20 s without data; server connections from a lost local address closed and spares dropped (netlink) | `proxy/vless/outbound/live*.go` | `XRAY_LIVE=off` |
| Removed: REALITY, Vision flow, the "dns"/"fakeDns" config sections (clear errors at start); splice stats and XUDP sweeper no longer tick while idle; `xray bench` | `infra/conf`, `main/bench.go`, `common/zsplice/stat.go`, `common/mux` | none |
| httpupgrade handshake limit of 8 s, sockets closed on a failed handshake | `transport/internet/httpupgrade` and others | none |

## How the governor decides
- It looks at connections that moved more than 256 KB; ticks are driven by traffic, there is no timer when idle.
- Base RTT: the lowest `TCP_INFO` RTT, from handshakes (downloads) or the upload socket itself.
- Download: limited with `SO_RCVBUF`. Upload: the copy waits on `TIOCOUTQ`; `SO_SNDBUF` does not hold splice back.
- A long trip at a low rate is either a slower link or a longer way, and these look the same. A short drain (about half
  a second of small windows) tells them apart. Guessing without the drain made a varying link much worse.
- Downloads are limited only after 3 s and 4 MB without a pause or a new request on that connection (`paceSustain`,
  `asked`): a video or a page comes in pieces, each after a request, and somebody waits for it. Before this rule reels
  were limited nearly all the time and stalled more than with the original on a weak link.
- The rate is the best of the last 48 ticks (about 5 s), so a dip of the cell does not throttle what follows.
- Without a round trip sample for 5 s (`XRAY_PREWARM=0`, a pool that gave up) all limits are lifted; before this rule a
  longer way left the download at 7 of 39 Mbit/s for good.

## Measured (simulation only, never run on the real device)
Virtual machine with an ARM 3.16 kernel, RTT 50 ms, 40/15 Mbit, httpupgrade, before -> after:
ping during a download 400 -> 87 ms, during an upload 472 -> 76 ms, same speed (39 and 14.6 Mbit/s); a page
1.01 -> 0.62 s; a page during a download 4.16 -> 0.97 s; CPU for pages -22 %, for downloads about +2 %.

Reels (`bench/many.sh`, 4 Mbit/s video, link varying between 15 and 100 %), seconds of stalling in 80 s, original /
previous build / this build: weak link (12 Mbit/s) 2.1 / 3.2 / 2.0; 1.5 s outage every 17 s 3.0 / 5.2 / 1.9; another device
downloading 5.9 / 8.3 / 4.2. Runs differ a lot: the same binary gave 0 to 7 s, so compare averages of 6 runs or more.

The server's congestion control matters more than the client (`CC=bbr|cubic`, `LOSS=`), seconds of stalling, original / this
build, runs of 70 to 80 s: loss 0.5 % cubic 29 / 28.5, bbr 0 / 0.1; loss 0.1 % cubic 6.8 / 5.2, bbr 0 / 0. Without loss bbr
is worse: weak link 4.7 / 4.7 (cubic 2.1 / 2.0), another device downloading 16.5 / 15.8 (cubic 5.9 / 4.2).

Held acknowledgements: the panel's "TCP boost" sets `tcp_delack_seg=60` above 24 Mbit/s and takes it back below 8, for all
connections. High quality reels switch it on for 5 to 30 s. With 0.1 % loss, 65 s of reels, in the virtual machine with a
kernel patched to hold them (`bench/vm/holdacks.py`), stalls with normal ACKs / held / held and this build: httpupgrade and
tcp, 24 runs each, 5.7 / 7.1 / 5.9 s (single batches of 5 contradict each other); httpupgrade over TLS, 8 runs each, 6.6 / 9.8 / 8.2 s (the host was short of CPU). No loss:
no difference seen. Downloads keep the held ACKs after their first 3 s, but only while all connections
together bring 3 MB/s or more: a slow one may be a video in one piece. No change of speed was measured there. Below TLS the socket itself is wrapped
(`ackConn`), because TLS waits inside a record.

Second dials (hedges) are limited to 6 at a time (`hedgeMost`). Without the limit a storm of TLS connections had 2.5 times
the sockets and 1.6 times the memory of the original; with it both are like the original (`bench/soak_tls.py`).

## Known limits
- The first 3 s of a big download are not limited: the ping rises for that long. The same goes for downloads in many
  small ranges and for a video that another device fetches in pieces.
- Uploads over TLS or ws are not governed.
- Download and upload together: 28.2/14.3 -> 35.4/10.3 Mbit/s (httpupgrade), it varies from run to run.
- When the way becomes much longer in the middle of a download (160 -> 320 ms), it is slower for about 6 s.
- The long abort test (`bench/soak.py`, 4320 connections) ran under `qemu-arm`, where the governor is inactive. With it
  active: `bench/vm/stress.py` (aborts in mid-download, a dead link, a slow client, md5 of the data).
- `half` tests fail when the server takes over 1 s to answer after the client's half-close. The original does the same
  (default UplinkOnly/DownlinkOnly).
- One race report in `headers/http` `Conn.Close`: official code, not from these patches.

## Traps when testing
- `reels.py` must send requests of a realistic size (hundreds of bytes). Under 120 bytes they count as HTTP/2
  housekeeping and the governor takes the video for a download.
- On kernels like 3.16/3.18, SO_RCVBUF freezes `window_clamp`: the window can shrink but not grow. `setWindow` raises the
  clamp each time. A recent kernel hides this; test changes of the window in the virtual machine (`bench/vm/jump.sh`).
- If `sysctl tcp_congestion_control=cubic` is refused in the namespace, the server silently stays on bbr. Set it outside too.
- `qemu-arm` (user mode) returns 4 bytes for `TCP_INFO`: RTT 0, so the governor never starts. Use native amd64 builds
  or a virtual machine (`bench/vm`).
- `bench/vm` holds the scripts only. The kernel (Debian jessie `linux-image-3.16.0-6-armmp-lpae`), busybox and the
  test servers have to be fetched or built, and paths adjusted.
- Use cubic on the server side; bbr hides most of the queue.
- PGO was tried and gave nothing measurable.

## Next steps worth considering
1. Run on the device: `pidof xray` and `VmRSS` after a day, ping during a download with `XRAY_LOWPING` on and off.
2. Long abort test with the governor active, in the virtual machine.
3. Governor for uploads over TLS/ws, if the owner uses them.
