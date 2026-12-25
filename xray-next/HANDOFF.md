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
| `UI-GUIDE.md` | For whoever builds the panel: every change explained, all switches, the statistics file (Arabic) |
| `bench/` | The simulators and measuring scripts |

Build with `build.sh`. A plain `go build` misses the overlay (and `GODEBUG=goindex=0` is needed, or go ignores it).
Go 1.24.7. The result must have sha256 `4768d6547d50156923912a51a6772114c65e9f1415b234d6010063ff7b64dd5e`.

## What 2-warm.patch adds
| Feature | Where | Switch |
|---|---|---|
| Connections opened ahead of need, replacement for a slow dial, cached server address | `proxy/vless/outbound/warm.go` | `XRAY_PREWARM=0`, `XRAY_HEDGE_MS=0` |
| Ping governor: keeps only rate x (RTT + reserve) in flight | `proxy/vless/outbound/pace.go` | `XRAY_LOWPING=off`, `XRAY_LOWPING_MS` |
| Limit asked before each upload round | `common/zsplice/copy_linux.go` (`CopyLimited`), `proxy/uplink` (`Pace`) | same |
| ws/TLS download by one goroutine without a pipe | `proxy/vless/outbound/splice_linux.go` (`runDirect`) | `XRAY_DIRECT_COPY=off` |
| ChaCha20 first with the Chrome fingerprint | `transport/internet/tls/chacha.go` | `XRAY_CHACHA_FIRST=off` |
| DNS mux session kept about a minute, a silent one replaced after 3 s | `common/mux` | none |
| httpupgrade handshake limit of 8 s, sockets closed on a failed handshake | `transport/internet/httpupgrade` and others | none |

## How the governor decides
- It looks at connections that moved more than 256 KB; ticks are driven by traffic, there is no timer when idle.
- Base RTT: the lowest `TCP_INFO` RTT, from handshakes (downloads) or the upload socket itself.
- Download: limited with `SO_RCVBUF`. Upload: the copy waits on `TIOCOUTQ`; `SO_SNDBUF` does not hold splice back.
- A long trip at a low rate is either a slower link or a longer way, and these look the same. A short drain (about half
  a second of small windows) tells them apart. Guessing without the drain made a varying link much worse.

- Without a round trip sample for 5 s (`XRAY_PREWARM=0`, a pool that gave up) all limits are lifted; before this rule a
  longer way left the download at 7 of 39 Mbit/s for good.

## Measured (simulation only, never run on the real device)
Virtual machine with an ARM 3.16 kernel, RTT 50 ms, 40/15 Mbit, httpupgrade, before -> after:
ping during a download 400 -> 87 ms, during an upload 472 -> 76 ms, same speed (39 and 14.6 Mbit/s); a page
1.01 -> 0.62 s; a page during a download 4.16 -> 0.97 s; CPU for pages -22 %, for downloads about +2 %.

With `net.core.rmem_max=163840` (native amd64 build, simulated link of 130 Mbit/s, RTT 50 ms, httpupgrade, one download, median of 3,
`bench/rate130.sh`), Mbit/s:
| Link | governor off | before the rcvbuf fix | with it | with it, `XRAY_LOWPING_MS=100` |
|---|---|---|---|---|
| steady 130 | 125 | 32 | 125 | 125 |
| varying 52-130 | 78 | 26 | 80 | 80 |

`setWindow` (warm_linux.go) uses `SO_RCVBUFFORCE`, which `rmem_max` does not cap. It needs CAP_NET_ADMIN (root has it), without it falls back to `SO_RCVBUF`.

## Known limits
- Uploads over TLS or ws are not governed.
- Download and upload together: 28.2/14.3 -> 35.4/10.3 Mbit/s (httpupgrade), it varies from run to run.
- When the way becomes much longer in the middle of a download (160 -> 320 ms), it is slower for about 6 s.
- The long abort test (`bench/soak.py`, 4320 connections) ran under `qemu-arm`, where the governor is inactive. With it
  active: `bench/vm/stress.py` (aborts in mid-download, a dead link, a slow client, md5 of the data).
- `half` tests fail when the server takes over 1 s to answer after the client's half-close. The original does the same
  (default UplinkOnly/DownlinkOnly).
- One race report in `headers/http` `Conn.Close`: official code, not from these patches.

## Traps when testing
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
