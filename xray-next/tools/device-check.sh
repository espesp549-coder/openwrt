#!/bin/sh
# device-check.sh: watches xray on the router itself (busybox sh). The only real numbers this project has.
#
#   sh device-check.sh start [minutes]   record every N minutes (default 10) in the background
#   sh device-check.sh stop              stop recording
#   sh device-check.sh report            what happened: restarts, memory, CPU, sockets, the kernel's ACK setting
#   sh device-check.sh ping <host> [n]   n pings (default 20): run once idle, once during a speed test on the phone
#   sh device-check.sh now               one line now
#
# Writes to LOG (default /tmp/xray-check.log, gone after a reboot; keeps the last 2000 lines). Reads only /proc
# and the statistics file; changes nothing in xray or the panel.
LOG=${LOG:-/tmp/xray-check.log}
PIDF=/tmp/xray-check.pid
HZ=100

line() {
	p=$(pidof xray | cut -d' ' -f1)
	t=$(date +%s)
	if [ -z "$p" ] || [ ! -r /proc/$p/stat ]; then
		echo "$t pid=none"
		return
	fi
	set -- $(sed 's/^.*) //' /proc/$p/stat)
	cpu=$(( ${12} + ${13} ))          # utime + stime, ticks
	thr=${18}
	rss=$(awk '/^VmRSS/{print $2}' /proc/$p/status)
	hwm=$(awk '/^VmHWM/{print $2}' /proc/$p/status)
	fds=$(ls /proc/$p/fd 2>/dev/null | wc -l)
	tcp=$(cat /proc/net/tcp /proc/net/tcp6 2>/dev/null | awk '$4=="01"' | wc -l)
	dack=$(cat /proc/sys/net/ipv4/tcp_delack_seg 2>/dev/null || echo -)
	load=$(cut -d' ' -f1 /proc/loadavg)
	free=$(awk '/^MemAvailable/{a=$2} /^MemFree/{f=$2} END{print a ? a : f}' /proc/meminfo)
	echo "$t pid=$p cpu=$cpu rss=$rss hwm=$hwm thr=$thr fds=$fds tcp=$tcp delack=$dack load=$load memfree=$free"
}

case "$1" in
start)
	[ -f $PIDF ] && kill -0 "$(cat $PIDF)" 2>/dev/null && { echo "already recording"; exit 0; }
	m=${2:-10}
	(
		while :; do
			line >>"$LOG"
			n=$(wc -l <"$LOG")
			[ "$n" -gt 2000 ] && tail -n 1500 "$LOG" >"$LOG.t" && mv "$LOG.t" "$LOG"
			sleep $((m * 60))
		done
	) >/dev/null 2>&1 &
	echo $! >$PIDF
	echo "recording every $m min in $LOG; 'sh $0 report' tomorrow"
	;;
stop)
	[ -f $PIDF ] && kill "$(cat $PIDF)" 2>/dev/null; rm -f $PIDF; echo stopped
	;;
now) line ;;
report)
	[ -s "$LOG" ] || { echo "no records yet: sh $0 start"; exit 1; }
	awk -v hz=$HZ '
	{ for (i = 2; i <= NF; i++) { split($i, kv, "="); v[kv[1]] = kv[2] } t = $1 }
	v["pid"] == "none" { down++; next }
	{
		n++
		if (n == 1) { t0 = t; p0 = v["pid"]; r0 = v["rss"] }
		if (lp != "" && v["pid"] != lp) restarts++
		if (lp == v["pid"] && t > lt) { dc = v["cpu"] - lc; dt = t - lt; if (dc >= 0) { busy += dc; span += dt } }
		if (v["rss"] > rmax) rmax = v["rss"]; if (rmin == "" || v["rss"] < rmin) rmin = v["rss"]
		if (v["fds"] > fmax) fmax = v["fds"]
		if (v["delack"] > 1) held++
		lp = v["pid"]; lc = v["cpu"]; lt = t; rl = v["rss"]; fl = v["fds"]
	}
	END {
		printf "records: %d over %.1f hours\n", n, (lt - t0) / 3600
		printf "restarts (pid changed): %d   xray not running: %d records\n", restarts, down
		printf "memory (VmRSS KB): first %d  lowest %d  highest %d  last %d\n", r0, rmin, rmax, rl
		if (span > 0) printf "CPU of xray: %.1f %% on average\n", busy / hz / span * 100
		printf "open files: highest %d  last %d\n", fmax, fl
		printf "ACKs held back by the kernel (tcp_delack_seg > 1): %d of %d records\n", held, n
		if (restarts > 0) print "-> xray restarted: send the last 50 lines of the xray log"
		if (n > 6 && rl > r0 * 2 && rl > 30000) print "-> memory doubled: record a few more hours and send the report"
	}' "$LOG"
	;;
ping)
	h=$2; c=${3:-20}
	[ -n "$h" ] || { echo "usage: sh $0 ping <host> [count]"; exit 1; }
	ping -c "$c" "$h" | tail -2
	;;
*) sed -n 2,11p "$0" ;;
esac
