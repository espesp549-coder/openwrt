#!/usr/bin/python3
"""Sample xlite_gro parameters on a fixed period and write one line per sample.

usage: sample.py <period_ms> <max_secs> <out.tsv> [stop_after_trip_secs]
Columns: t_ms (monotonic, from start) enabled trips lease_expired rx_diverted gro_delivered renew_ms
Stops at max_secs, or stop_after_trip_secs after the first sample with enabled == 0
once enabled had been 1. At the end prints a summary:
  trip_ms        first sample with enabled 0 (after being 1)
  last_div_ms    last sample where rx_diverted changed
  f5_ms          last_div_ms - trip_ms (time from trip to rx_diverted stops growing)
"""
import sys, time
P = "/sys/module/xlite_gro/parameters/"
period = int(sys.argv[1]) / 1000.0
max_secs = float(sys.argv[2])
out = open(sys.argv[3], "w")
tail = float(sys.argv[4]) if len(sys.argv) > 4 else 2.0
names = ["enabled", "trips", "lease_expired", "rx_diverted", "gro_delivered", "renew"]
fds = {n: open(P + n) for n in names}
def rd(n):
    f = fds[n]; f.seek(0); return int(f.read().strip())
t0 = time.monotonic(); nxt = t0
seen_on = False; trip = None; last_div = None; prev_div = None; nsamp = 0
while True:
    now = time.monotonic(); t = (now - t0) * 1000
    v = [rd(n) for n in names]
    nsamp += 1
    out.write("%.1f\t%s\n" % (t, "\t".join(map(str, v))))
    en, div = v[0], v[3]
    if en == 1: seen_on = True
    if seen_on and en == 0 and trip is None: trip = t
    if prev_div is not None and div != prev_div: last_div = t
    prev_div = div
    if now - t0 > max_secs: break
    if trip is not None and t - trip > tail * 1000: break
    nxt += period
    d = nxt - time.monotonic()
    if d > 0: time.sleep(d)
out.close()
print("samples=%d period_ms=%d" % (nsamp, period * 1000))
print("trip_ms=%s" % ("%.1f" % trip if trip is not None else "none"))
print("last_div_ms=%s" % ("%.1f" % last_div if last_div is not None else "none"))
if trip is not None and last_div is not None:
    print("f5_ms=%.1f" % max(0.0, last_div - trip))
else:
    print("f5_ms=none")
