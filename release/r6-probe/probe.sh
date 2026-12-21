#!/bin/sh
# xlite_gro r6 device probe (probe_only). POSIX sh / busybox. Never rmmod -f. Never sets probe_only=0.
KO=/tmp/xlite_gro.ko
WANT_UNAME="3.18.31 #1 PREEMPT Fri Oct 12 12:15:16 PDT 2018"
WANT_SHA=08e261ab714b6f7043e42208473bb00c6f3728df062cd068999bcee4077180e4
P=/sys/module/xlite_gro/parameters
LOG=/tmp/xg_probe.log
MARK=/tmp/xg_crash
SECS=120

# a) kernel and module identity
U="$(uname -r) $(uname -v)"
[ "$U" = "$WANT_UNAME" ] || { echo "ABORT: kernel is [$U], want [$WANT_UNAME]"; exit 1; }
[ -f "$KO" ] || { echo "ABORT: $KO not found (copy xlite_gro.ko to /tmp)"; exit 1; }
S=$(sha256sum "$KO" | cut -d' ' -f1)
[ "$S" = "$WANT_SHA" ] || { echo "ABORT: $KO sha256 $S, want $WANT_SHA"; exit 1; }

# b) refuse a second run or a run after a crash
if grep -q '^xlite_gro ' /proc/modules; then echo "ABORT: xlite_gro already loaded"; exit 1; fi
[ -e "$MARK" ] && { echo "ABORT: $MARK exists (previous probe did not finish: check for a crash, then rm $MARK)"; exit 1; }

# c) load in probe_only mode from RAM, delete the file, enable, lease keeper
date > "$MARK"
insmod "$KO" probe_only=1 || { echo "ABORT: insmod failed"; rm -f "$MARK"; dmesg | tail -5; exit 1; }
rm -f "$KO"
[ "$(cat $P/probe_only)" = 1 ] || { echo "ABORT: probe_only is not 1"; exit 1; }
echo 1 > $P/enabled || { echo "ABORT: enabled=1 failed"; exit 1; }
( while :; do echo 1 > $P/renew; sleep 5; done ) &
KEEPER=$!
echo "probe started: keeper pid $KEEPER, logging to $LOG for ${SECS}s"

# d) sample every 2 s
DN=$(dmesg | wc -l)
: > "$LOG"
T=0
while [ $T -lt $SECS ]; do
  {
    echo "=== $(date '+%Y-%m-%d %H:%M:%S') t=${T}s"
    for f in $P/*; do echo "$(basename $f)=$(cat $f)"; done
    grep -E '^ *NET_(RX|TX):' /proc/softirqs
    echo "loadavg $(cat /proc/loadavg)"
    N=$(dmesg | wc -l)
    [ "$N" -gt "$DN" ] && dmesg | tail -n $((N - DN)) | grep -E 'xlite_gro|stall|throttl|hrtimer' | sed 's/^/dmesg: /'
    DN=$N
  } >> "$LOG"
  sleep 2; T=$((T + 2))
done

# e) stop and summarise (module stays loaded: no exit function by design)
echo 0 > $P/enabled
kill $KEEPER 2>/dev/null
rm -f "$MARK"
g() { cat $P/$1 2>/dev/null; }
EL=$(g probe_eligible); MG=$(g probe_mergeable); SEEN=$(g rx_seen); CL=$(g rx_cloned)
echo "===== xlite_gro r6 probe summary ($SECS s)"
echo "rx_seen=$SEEN probe_eligible=$EL probe_mergeable=$MG rx_diverted=$(g rx_diverted) gro_delivered=$(g gro_delivered)"
if [ "${EL:-0}" -gt 0 ]; then
  echo "merge ratio (probe: mergeable/eligible) = $((MG * 100 / EL))%  -> est. GRO ratio ~ $((EL * 10 / (EL - MG + 1)))/10 packets per merged skb"
  echo "cloned = $((CL * 100 / EL))% of eligible ($CL)"
else
  echo "no eligible TCP packets seen (was traffic running on rmnet_data0?)"
fi
echo "shared=$(g rx_shared) trips=$(g trips) trips_nomerge=$(g trips_nomerge) lease_expired=$(g lease_expired) unclone_fail=$(g unclone_fail)"
echo "dmesg matches:"; grep '^dmesg: ' "$LOG" || echo "  none"
echo "full log: $LOG   (module stays loaded with enabled=0; reboot to remove it; never rmmod -f)"
