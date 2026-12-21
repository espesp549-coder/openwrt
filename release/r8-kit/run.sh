#!/bin/sh
# xlite_gro r8 device kit: 4 modes x 60 s (probe, real, real+pshfix, real+pshfix+hold200), comparison table. POSIX sh / busybox.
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
SNAP="rx_seen rx_diverted gro_delivered probe_eligible probe_mergeable rx_cloned rx_shared unclone_fail trips trips_nomerge lease_expired poll_overruns idfix_rewritten psh_set psh_cleared sum_none sum_unnecessary sum_complete sum_partial batch_sum batch_n us_unclone us_gro us_restore psh_set head_frag1 head_frag0 pay_linear pay_paged truesize_sum $REASONS"
snap() { for f in $SNAP; do echo "$f $(g $f)"; done > $1; }
dv() { echo $(( $(awk -v k=$3 '$1==k{print $2}' $2) - $(awk -v k=$3 '$1==k{print $2}' $1) )); }
cpu() { head -1 /proc/stat; }

# mode: name probe_only idfix hold_us poll_overrun_n
run_mode() {
  name=$1
  echo 0 > $P/enabled
  echo $2 > $P/probe_only; echo 0 > $P/idfix; echo $3 > $P/pshfix; echo $4 > $P/hold_us; echo 1 > $P/poll_overrun_n
  [ "$2" = 0 ] && echo 12 > $P/min_ratio_x10      # as in the r6 device run; no_merge stays active
  echo "== mode $name: probe_only=$2 idfix=$3 hold_us=$4 poll_overrun_n=$5 (${SECS}s)"
  snap $OUT/$name.a; C0=$(cpu); B0=$(cat /sys/class/net/$IF/statistics/rx_bytes); DN=$(dmesg | wc -l)
  echo 1 > $P/enabled
  WP=
  if [ -n "$URL" ]; then ( while :; do wget -q -O /dev/null "$URL" 2>/dev/null; done ) & WP=$!; fi
  sleep $SECS
  [ -n "$WP" ] && { kill $WP 2>/dev/null; killall wget 2>/dev/null; }
  B1=$(cat /sys/class/net/$IF/statistics/rx_bytes); C1=$(cpu); EN=$(g enabled)
  echo 0 > $P/enabled
  snap $OUT/$name.b
  N=$(dmesg | wc -l); [ "$N" -gt "$DN" ] && dmesg | tail -n $((N - DN)) | grep -E 'xlite_gro|stall|throttl|hrtimer' > $OUT/$name.dmesg || : > $OUT/$name.dmesg
  A=$OUT/$name.a; B=$OUT/$name.b
  if [ "$2" = 1 ]; then EL=$(dv $A $B probe_eligible); MG=$(dv $A $B probe_mergeable)
    RATIO=$(awk -v e=$EL -v m=$MG 'BEGIN{r=0; if (e-m) r=e/(e-m); printf "%.2f", r}')"p"
  else RATIO=$(awk -v d=$(dv $A $B rx_diverted) -v g=$(dv $A $B gro_delivered) 'BEGIN{r=0; if (g) r=d/g; printf "%.2f", r}'); fi
  MBPS=$(awk -v b=$((B1 - B0)) -v s=$SECS 'BEGIN{printf "%.1f", b*8/s/1e6}')
  CPUS=$(echo "$C0 $C1" | awk '{n=(NF)/2; for(i=2;i<=n;i++){t+=$(i+n)-$i} si=$(8+n)-$8; id=$(5+n)-$5; a=0; b=0; if (t) { a=si*100/t; b=id*100/t }; printf "%.0f %.0f", a, b}')
  TOP=$(for r in $REASONS; do echo "$(dv $A $B $r) $r"; done | sort -rn | head -3 | awk '{printf "%s:%s ", $2, $1}')
  SN=$(dv $A $B sum_none); SU=$(dv $A $B sum_unnecessary); SC=$(dv $A $B sum_complete); SP=$(dv $A $B sum_partial)
  MIX=$(awk -v a=$SN -v b=$SU -v c=$SC -v d=$SP 'BEGIN{t=a+b+c+d; if(!t)t=1; printf "N%.0f/U%.0f/C%.0f/P%.0f", a*100/t, b*100/t, c*100/t, d*100/t}')
  SKB=$(awk -v h1=$(dv $A $B head_frag1) -v h0=$(dv $A $B head_frag0) -v l=$(dv $A $B pay_linear) -v pg=$(dv $A $B pay_paged) -v ts=$(dv $A $B truesize_sum) 'BEGIN{t=h1+h0; if(!t)t=1; lp=l+pg; if (!lp) lp=1; printf "hf%.0f/lin%.0f/ts%.0f", h1*100/t, l*100/lp, ts/t}')
  PSH=$(awk -v p=$(dv $A $B psh_set) -v e=$(dv $A $B probe_eligible) 'BEGIN{r=0; if (e) r=p*100/e; printf "%.0f%%", r}')
  echo "$name $RATIO $PSH $MBPS $CPUS $(dv $A $B trips) $(dv $A $B trips_nomerge) $(wc -l < $OUT/$name.dmesg) $MIX $SKB $TOP" >> $OUT/table.txt
  echo "   ratio=$RATIO Mbit/s=$MBPS softirq%/idle%=$CPUS trips+=$(dv $A $B trips) nomerge+=$(dv $A $B trips_nomerge) enabled_at_end=$EN dmesg_lines=$(wc -l < $OUT/$name.dmesg)"
  echo "   cloned+=$(dv $A $B rx_cloned) shared+=$(dv $A $B rx_shared) unclone_fail+=$(dv $A $B unclone_fail) idfix_rewritten+=$(dv $A $B idfix_rewritten) poll_overruns+=$(dv $A $B poll_overruns) us_unclone+=$(dv $A $B us_unclone) us_gro+=$(dv $A $B us_gro) psh_cleared+=$(dv $A $B psh_cleared) batch=$(dv $A $B batch_sum)/$(dv $A $B batch_n)"
  sed 's/^/   dmesg: /' $OUT/$name.dmesg
}

: > $OUT/table.txt
run_mode probe              1 0 0
run_mode real               0 0 0
run_mode real+pshfix        0 1 0
run_mode real+pshfix+hold200 0 1 200

echo 0 > $P/enabled
echo 1 > $P/probe_only; echo 0 > $P/idfix; echo 0 > $P/pshfix; echo 0 > $P/hold_us; echo 1 > $P/poll_overrun_n
kill $KEEPER 2>/dev/null
rm -f "$MARK"; sync
echo
echo "===== xlite_gro r8 comparison (${SECS}s per mode; ratio 'p' = probe estimate; Mbit/s = $IF rx)"
printf '%-22s %6s %5s %7s %8s %6s %5s %7s %6s %-16s %-18s %s\n' mode ratio psh% Mbit/s softirq% idle% trips nomerge dmesg ip_summed headfrag/linear/truesize top3_non_merge
while read m r ps mb si id tr nm dm mix skb top; do
  printf '%-22s %6s %5s %7s %8s %6s %5s %7s %6s %-16s %-18s %s\n' "$m" "$r" "$ps" "$mb" "$si" "$id" "$tr" "$nm" "$dm" "$mix" "$skb" "$top"
done < $OUT/table.txt
echo "enabled=0. Counters per mode in $OUT. Never rmmod -f; reboot to unload."
