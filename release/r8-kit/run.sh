#!/bin/sh
# xlite_gro r8 device kit: 7 modes x 60 s, comparison table, best mode marked. POSIX sh / busybox.
# usage: copy xlite_gro.ko, run.sh, SHA256SUMS to /tmp;  sh /tmp/run.sh [URL]
# Never rmmod -f (no exit function by design). The module stays loaded with enabled=0 until reboot.
URL=$1
D=$(cd "$(dirname "$0")" && pwd)
KO=$D/xlite_gro.ko
WANT_UNAME="3.18.31 #1 PREEMPT Fri Oct 12 12:15:16 PDT 2018"
P=/sys/module/xlite_gro/parameters
IF=rmnet_data0
SECS=60
OUT=/tmp/xg_r8
mkdir -p $OUT

echo "*** keep a download running on this router (through rmnet_data0) during ALL modes, or pass a URL as arg 1 ***"

# identity
U="$(uname -r) $(uname -v)"
[ "$U" = "$WANT_UNAME" ] || { echo "ABORT: kernel [$U], want [$WANT_UNAME]"; exit 1; }
grep -q '^xlite_gro ' /proc/modules && { echo "ABORT: xlite_gro already loaded (reboot first)"; exit 1; }
[ -f "$KO" ] && [ -f "$D/SHA256SUMS" ] || { echo "ABORT: need $KO and $D/SHA256SUMS"; exit 1; }
WANT_SHA=$(grep ' xlite_gro.ko$' "$D/SHA256SUMS" | cut -d' ' -f1)
S=$(sha256sum "$KO" | cut -d' ' -f1)
[ -n "$WANT_SHA" ] && [ "$S" = "$WANT_SHA" ] || { echo "ABORT: xlite_gro.ko sha256 $S, want $WANT_SHA"; exit 1; }

# persistent crash marker
MD=
for d in /data /cache /usrdata; do
  if [ -d "$d" ] && touch "$d/.xg_w" 2>/dev/null; then rm -f "$d/.xg_w"; MD=$d; break; fi
done
[ -n "$MD" ] || { echo "ABORT: no writable persistent dir among /data /cache /usrdata"; exit 1; }
MARK=$MD/xg_r8_crash
[ -e "$MARK" ] && { echo "previous run crashed (marker $MARK from $(cat $MARK)). Inspect, then rm $MARK"; exit 1; }
date > "$MARK"; sync

# load (RAM only), lease keeper
insmod "$KO" probe_only=1 || { echo "ABORT: insmod failed"; dmesg | tail -5; rm -f "$MARK"; exit 1; }
rm -f "$KO"
( while :; do echo 1 > $P/renew; sleep 5; done ) &
KEEPER=$!


g() { cat $P/$1 2>/dev/null || echo 0; }
REASONS="miss_new slot_collision seq_gap_fwd seq_back id_jump id_fixed no_df ttl_tos_diff doff_diff"
SNAP="rx_seen rx_diverted gro_delivered probe_eligible probe_mergeable trips trips_nomerge lease_expired poll_overruns psh_set psh_cleared unclone_fail batch_sum batch_n us_gro us_unclone sum_none $REASONS"
snap() { for f in $SNAP; do echo "$f $(g $f)"; done > $1
         awk '/^Ip:/{if(!h){for(i=1;i<=NF;i++){if($i=="ForwDatagrams")a=i; if($i=="InDelivers")b=i}; h=1} else print "ip_fwd " $a "\nip_deliver " $b}' /proc/net/snmp >> $1; }
dv() { echo $(( $(awk -v k=$3 '$1==k{print $2}' $2) - $(awk -v k=$3 '$1==k{print $2}' $1) )); }
cpu() { head -1 /proc/stat; }
pct() { awk -v a=$1 -v b=$2 'BEGIN{r=0; if (b) r=a*100/b; printf "%.0f", r}'; }

# run_mode <name> <probe_only> <pshfix> <hold_us> <hold_pkts> <poll_budget>
run_mode() {
  name=$1
  echo 0 > $P/enabled
  echo $2 > $P/probe_only; echo 0 > $P/idfix; echo $3 > $P/pshfix; echo $4 > $P/hold_us
  echo $5 > $P/hold_pkts; echo $6 > $P/poll_budget; echo 1 > $P/poll_overrun_n
  [ "$2" = 0 ] && echo 12 > $P/min_ratio_x10      # no_merge stays active
  echo "== mode $name: probe_only=$2 pshfix=$3 hold_us=$4 hold_pkts=$5 poll_budget=$6 (${SECS}s)"
  snap $OUT/$name.a; C0=$(cpu); B0=$(cat /sys/class/net/$IF/statistics/rx_bytes); DN=$(dmesg | wc -l)
  echo 1 > $P/enabled
  WP=
  if [ -n "$URL" ]; then ( while :; do wget -q -O /dev/null "$URL" 2>/dev/null; done ) & WP=$!; fi
  sleep $SECS
  [ -n "$WP" ] && { kill $WP 2>/dev/null; killall wget 2>/dev/null; }
  B1=$(cat /sys/class/net/$IF/statistics/rx_bytes); C1=$(cpu)
  echo 0 > $P/enabled
  snap $OUT/$name.b
  N=$(dmesg | wc -l)
  if [ "$N" -gt "$DN" ]; then dmesg | tail -n $((N - DN)) | grep -E 'xlite_gro|stall|throttl|hrtimer|BUG|WARNING|Oops' > $OUT/$name.dmesg; else : > $OUT/$name.dmesg; fi
  A=$OUT/$name.a; B=$OUT/$name.b
  if [ "$2" = 1 ]; then
    EL=$(dv $A $B probe_eligible); MG=$(dv $A $B probe_mergeable)
    RATIO=$(awk -v e=$EL -v m=$MG 'BEGIN{r=0; if (e-m) r=e/(e-m); printf "%.2f", r}')p
  else
    RATIO=$(awk -v d=$(dv $A $B rx_diverted) -v g=$(dv $A $B gro_delivered) 'BEGIN{r=0; if (g) r=d/g; printf "%.2f", r}')
  fi
  MBPS=$(awk -v b=$((B1 - B0)) -v s=$SECS 'BEGIN{printf "%.1f", b*8/s/1e6}')
  CPUS=$(echo "$C0 $C1" | awk '{n=NF/2; for(i=2;i<=n;i++) t+=$(i+n)-$i; si=$(8+n)-$8; id=$(5+n)-$5; a=0; b=0; if (t) { a=si*100/t; b=id*100/t }; printf "%.0f %.0f", a, b}')
  TOP=$(for r in $REASONS; do echo "$(dv $A $B $r) $r"; done | sort -rn | head -3 | awk '{printf "%s:%s,", $2, $1}')
  BATCH=$(awk -v s=$(dv $A $B batch_sum) -v n=$(dv $A $B batch_n) 'BEGIN{r=0; if (n) r=s/n; printf "%.1f", r}')
  FWD=$(pct $(dv $A $B ip_fwd) $(( $(dv $A $B ip_fwd) + $(dv $A $B ip_deliver) )))
  DM=$(wc -l < $OUT/$name.dmesg)
  echo "$name $RATIO $MBPS $CPUS $(dv $A $B trips) $DM $(dv $A $B psh_cleared) $BATCH $FWD $TOP" >> $OUT/table.txt
  echo "   ratio=$RATIO Mbit/s=$MBPS softirq/idle=$CPUS trips+=$(dv $A $B trips) nomerge+=$(dv $A $B trips_nomerge) lease_expired+=$(dv $A $B lease_expired) dmesg=$DM"
  echo "   psh_set+=$(dv $A $B psh_set) psh_cleared+=$(dv $A $B psh_cleared) unclone_fail+=$(dv $A $B unclone_fail) poll_overruns+=$(dv $A $B poll_overruns) us_gro+=$(dv $A $B us_gro) batch=$BATCH ip_fwd+=$(dv $A $B ip_fwd) ip_deliver+=$(dv $A $B ip_deliver)"
  sed 's/^/   dmesg: /' $OUT/$name.dmesg
}

: > $OUT/table.txt
#        name                    probe psh hold_us hold_pkts budget
run_mode probe                   1     0   0       32        64
run_mode real                    0     0   0       32        64
run_mode real+psh                0     1   0       32        64
run_mode real+psh+hold100        0     1   100     32        64
run_mode real+psh+hold200        0     1   200     32        64
run_mode real+psh+hold400/p64    0     1   400     64        64
run_mode real+psh+hold200/p128   0     1   200     128       128

echo 0 > $P/enabled
echo 1 > $P/probe_only; echo 0 > $P/pshfix; echo 0 > $P/hold_us; echo 32 > $P/hold_pkts; echo 64 > $P/poll_budget
kill $KEEPER 2>/dev/null
rm -f "$MARK"; sync

# best: highest ratio among real modes with 0 trips and 0 dmesg lines; ties -> higher idle%
BEST=$(awk '$2 !~ /p$/ && $6 == 0 && $7 == 0 { if ($2 > br || ($2 == br && $5 > bi)) { br = $2; bi = $5; b = $1 } } END { print b }' $OUT/table.txt)
echo
echo "===== xlite_gro r8 comparison (${SECS}s per mode; ratio 'p' = probe estimate; Mbit/s = $IF rx; fwd% = ForwDatagrams share of IP input)"
printf '%-24s %6s %7s %8s %6s %5s %5s %11s %6s %5s %s\n' mode ratio Mbit/s softirq% idle% trips dmesg psh_cleared batch fwd% top3_non_merge
while read m r mb si id tr dm pc ba fw top; do
  mk=" "; [ "$m" = "$BEST" ] && mk="*"
  printf '%-24s %6s %7s %8s %6s %5s %5s %11s %6s %5s %s\n' "$mk$m" "$r" "$mb" "$si" "$id" "$tr" "$dm" "$pc" "$ba" "$fw" "$top"
done < $OUT/table.txt
echo "best mode (*): ${BEST:-none qualified (every real mode had trips or dmesg lines)}"
echo "enabled=0. Counters per mode in $OUT. Never rmmod -f; reboot to unload."
