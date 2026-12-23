# Defects found so far, and how each one hid

Every entry was in the patches added after the owner's work, none in the owner's own patch. Use it as a
checklist: for each changed function, ask whether any of these can happen there.

## Delivery and features
1. First delivery missed the owner's socks uplink splice, named a switch wrongly (`XRAY_UPLINK_SPLICE`),
   lacked `XRAY_SPLICE_PLAIN` and the statistics file. Found by comparing the two binaries function by
   function. Check: verify.sh `feat`, and diff the switch list against the owner's binary.
2. The panel rejects `/` in XrayEnv values: advice to set `XRAY_CPUPROFILE=/tmp/x` could not work.

## Ping governor (pace.go)
3. It limited reels and pages as if they were downloads (887 of 894 readings). A video comes in pieces, each
   after a request: limit only after 3 s and 4 MB without a pause or a request. Hid because the bench sent
   8-byte requests (under the 120-byte threshold); real requests are hundreds of bytes.
4. On kernels like 3.16/3.18, `SO_RCVBUF` freezes `window_clamp`: the window shrinks but never grows back, so
   the speed stayed low after the signal improved. A recent kernel hides it: test in `bench/vm`.
5. Without a round-trip sample for a while (`XRAY_PREWARM=0`) the limit stayed and the download stuck at 7
   of 39 Mbit/s. Lift all limits when it cannot measure.
6. At a base RTT of about 150 ms and more it could re-probe again and again; a clock going backwards froze
   it; a handover wiped the rate it had learnt.

## Prewarm and second dials (warm.go)
7. During an outage the spare connections kept retrying and burnt CPU for nothing.
8. Second dials (hedges) had no limit: when all dials were late, each got another one, 2.5 x the sockets and
   1.6 x the memory of the original under a TLS storm. Now at most 6 at a time. Ask of any new dial: what
   bounds it when everything is slow at once?

## Acknowledgements (ack_linux.go)
9. `TCP_QUICKACK` on the TCP socket did nothing below TLS: TLS waits inside a record, so the reads that count
   are its own. The socket inside crypto/tls, uTLS and REALITY had to be wrapped before any concurrent use.
10. `XRAY_QUICKACK=auto` meant "always on". Unknown values must mean the default.
11. A reel fetched as one big file stopped asking for ACKs after 3 s; now only while all traffic together is
    at least 3 MB/s.

## Official code (fixed, or listed as known)
12. httpupgrade waited without a limit for a server that accepted and stayed silent (now 8 s); a failed TLS
    handshake left the socket open.
13. A race in `headers/http` Conn.Close/Write, present without the patches: in `tools/known-races.txt`.

## Patterns behind them
- Tests that were too kind (tiny requests, a recent kernel, a link that never changes, one run).
- A rule that is right for big downloads applied to everything.
- Something that multiplies under stress (retries, second dials) without a bound.
- A value outside the expected set handled by accident.
- A counter or flag released only on the success path (a slot kept for good after an error), or a flag that
  can be set but never cleared when the setting goes back.
