#!/bin/bash
# G5 phase 2: tests of brief section 7 on the QEMU guest. Group from the kernel cmdline (g5group=...).
# Rules: xlite_gro is loaded only here (QEMU guest). Never `rmmod -f`.
. /opt/g5/p2lib.sh
. /opt/g5/r10lib.sh
GROUP=$(sed -n 's/.*g5group=\([^ ]*\).*/\1/p' /proc/cmdline)
echo "=== G5 BEGIN ==="
echo "G5 PHASE2 GROUP=$GROUP"
# name = [r8]<group>[xN]: r8 = the r8 module instead of the current one; xN = repetition N
GRP=${GROUP%x[0-9]}; case $GRP in r8*) KO=$G/mod/r8/xlite_gro.ko; GRP=${GRP#r8} ;; esac
uname -a | tee $R/uname_a.txt; echo "G5UTS: $(uname -v)"
$G/dmesg_check.sh start boot
T0=$(date +%s)

setup_net() { # brief 5.4 topology (topo.sh) + servers; NO_RMNET=1 skips rmnet_data0 (test 13)
  if [ -n "$NO_RMNET" ]; then
    sed '/rmnet_data0\|veth-srv/d' $G/topo.sh > /tmp/topo_nor.sh; sh /tmp/topo_nor.sh > $R/topo.txt 2>&1
    ip netns exec srv ip link set lo up
    return   # test 13 starts the servers after rmnet_data0 exists (10.0.0.1 is on veth-srv)
  fi
  $G/topo.sh > $R/topo.txt 2>&1
  $G/servers.sh 2>&1 | tee $R/servers.txt
}

# ---------------------------------------------------------------- test 0
test_0() {
  t_begin 0
  echo "ko sha256: $(sha256sum $KO)"; echo "vermagic=$(modinfo -F vermagic $KO)"
  insmod $KO; local rc=$?; echo "insmod exit=$rc"
  lsmod | grep xlite_gro
  dmesg | grep 'xlite_gro:' | tail -3
  ip link show xgro0 | tee $R/t0_link.txt
  ethtool -k xgro0 > $R/t0_ethtool.txt 2>&1; grep -E 'generic-receive-offload' $R/t0_ethtool.txt
  $G/params.sh | tee $R/t0_params.txt
  local up=no; grep -q '<[^>]*\bUP\b' $R/t0_link.txt && up=yes
  local gro=$(sed -n 's/^generic-receive-offload: //p' $R/t0_ethtool.txt)
  local v=FAIL
  [ $rc = 0 ] && [ $up = no ] && [ "$gro" = "on [fixed]" ] && [ "$(cget enabled)" = 0 ] && [ "$(cget attach)" = 0 ] && v=PASS
  t_end $v "insmod=$rc xgro0_up=$up gro=[$gro] enabled=$(cget enabled) attach=$(cget attach)"
}

# ---------------------------------------------------------------- test 1
test_1() {
  t_begin 1
  local d; d=$(dl - http://10.0.0.1:8080/big1g.bin big1g.bin); local m=$?; echo "$d"
  cnt $R/t1_cnt.txt
  local v=FAIL; [ $m = 0 ] && [ "$(cget attach)" = 0 ] && [ "$(cget rx_seen)" = 0 ] && [ "$(cget enabled)" = 0 ] && v=PASS
  t_end $v "$d attach=$(cget attach) rx_seen=$(cget rx_seen)"
}

# ---------------------------------------------------------------- test 2
test_2() {
  t_begin 2
  setp probe_only 1; setp enabled 1; lease_start
  local d; d=$(dl - http://10.0.0.1:8080/big1g.bin big1g.bin); local m=$?; echo "$d"
  cnt $R/t2_mid.txt
  local B=$R/cnt_2_before.txt M=$R/t2_mid.txt
  local div=$(cdelta $B $M rx_diverted) el=$(cdelta $B $M probe_eligible) mg=$(cdelta $B $M probe_mergeable)
  local cl=$(cdelta $B $M rx_cloned) sh=$(cdelta $B $M rx_shared) uf=$(cdelta $B $M unclone_fail) seen=$(cdelta $B $M rx_seen)
  local ratio=$(awk -v a=$mg -v b=$el 'BEGIN{printf "%.3f", b?a/b:0}')
  setp enabled 0; setp probe_only 0; lease_stop
  local v=FAIL; [ $m = 0 ] && [ $div = 0 ] && [ $el -gt 0 ] && v=PASS
  t_end $v "$d rx_seen+=$seen rx_diverted+=$div probe_eligible+=$el probe_mergeable+=$mg mergeable/eligible=$ratio rx_cloned+=$cl rx_shared+=$sh unclone_fail+=$uf"
}

# ---------------------------------------------------------------- test 3
cpu_run() { # cpu_run <label> <cmd...>: cpu deltas (jiffies) around a command -> $R/cpu_<label>.txt
  local lab=$1; shift
  $G/cpu_snapshot.sh > $R/cpu_${lab}_a.txt
  "$@"; local rc=$?
  $G/cpu_snapshot.sh > $R/cpu_${lab}_b.txt
  $G/cpu_snapshot.sh diff $R/cpu_${lab}_a.txt $R/cpu_${lab}_b.txt > $R/cpu_${lab}.txt
  return $rc
}
test_3() {
  t_begin 3
  setp probe_only 0
  echo "-- baseline enabled=0"
  cpu_run t3_off_iperf iperf - 30 $R/t3_iperf_off.json > $R/t3_rate_off.txt
  cpu_run t3_off_dl dl - http://10.0.0.1:8080/big1g.bin big1g.bin > $R/t3_dl_off.txt
  echo "iperf off: $(cat $R/t3_rate_off.txt) Mbit/s cpu: $(cat $R/cpu_t3_off_iperf.txt)"; echo "dl off: $(cat $R/t3_dl_off.txt) cpu: $(cat $R/cpu_t3_off_dl.txt)"
  echo "-- real mode enabled=1"
  setp enabled 1; lease_start
  python3 $G/sample.py 100 400 $R/t3_samples.tsv 1 > $R/t3_trip.txt &   # time from enabled=1 to a trip (r5 no_merge)
  local sp=$!
  cnt $R/t3_on_a.txt
  cpu_run t3_on_dl dl - http://10.0.0.1:8080/big1g.bin big1g.bin > $R/t3_dl_on.txt; local m=$?
  cnt $R/t3_on_b.txt
  kill $sp 2>/dev/null; wait $sp 2>/dev/null; cat $R/t3_trip.txt
  # r5: download after the trip (module loaded, enabled was 1, diverting stopped by the trip)
  dl - http://10.0.0.1:8080/big1g.bin big1g.bin > $R/t3_dl_after.txt; cat $R/t3_dl_after.txt
  # second enabled=0 baseline right after (TCG drifts a lot between minutes): baseline = mean of the two
  setp enabled 0; lease_stop
  dl - http://10.0.0.1:8080/big1g.bin big1g.bin > $R/t3_dl_off2.txt; cat $R/t3_dl_off2.txt
  setp enabled 1; lease_start
  cpu_run t3_on_iperf iperf - 30 $R/t3_iperf_on.json > $R/t3_rate_on.txt
  echo "iperf on: $(cat $R/t3_rate_on.txt) Mbit/s cpu: $(cat $R/cpu_t3_on_iperf.txt)"; echo "dl on: $(cat $R/t3_dl_on.txt) cpu: $(cat $R/cpu_t3_on_dl.txt)"
  grep -q ' MATCH$' $R/t3_dl_on.txt; m=$?
  local A=$R/t3_on_a.txt B=$R/t3_on_b.txt
  local div=$(cdelta $A $B rx_diverted) del=$(cdelta $A $B gro_delivered)
  local cl=$(cdelta $A $B rx_cloned) sh=$(cdelta $A $B rx_shared) uf=$(cdelta $A $B unclone_fail) tr=$(cdelta $A $B trips)
  local ratio=$(awk -v a=$div -v b=$del 'BEGIN{printf "%.2f", b?a/b:0}')
  local tnm=$(cdelta $A $B trips_nomerge) ttrip=$(sed -n 's/^trip_ms=//p' $R/t3_trip.txt)
  local ms_off1=$(sed 's/.*ms=\([0-9]*\).*/\1/' $R/t3_dl_off.txt) ms_off2=$(sed 's/.*ms=\([0-9]*\).*/\1/' $R/t3_dl_off2.txt)
  local ms_off=$(( (ms_off1 + ms_off2) / 2 )) ms_aft=$(sed 's/.*ms=\([0-9]*\).*/\1/' $R/t3_dl_after.txt)
  local aft_ok=0; grep -q ' MATCH$' $R/t3_dl_after.txt && [ "$ms_aft" -le "$ms_off" ] && aft_ok=1
  # r5 rule: PASS if ratio > 4, or if it tripped with no_merge and the download after the trip is not slower than enabled=0
  local ok=$(awk -v r=$ratio 'BEGIN{print (r>4)?1:0}')
  [ $ok = 0 ] && [ "$tnm" -ge 1 ] && [ $aft_ok = 1 ] && ok=1
  local v=FAIL; [ $m = 0 ] && [ $ok = 1 ] && v=PASS
  # stays enabled (lease keeper running) for tests 4 and 5
  echo "NOTE (QEMU limits): sender and receiver share the single vCPU (each veth xmit is processed in softirq before the next segment is sent), and TCP transmits clones, so neither the merge ratio nor rx_cloned in QEMU predicts the device."
  t_end $v "r5: trips_nomerge+=$tnm time_to_trip_ms=$ttrip dl_after_trip_ms=$ms_aft vs enabled0_ms=$ms_off (mean of $ms_off1 and $ms_off2) ($([ $aft_ok = 1 ] && echo not-slower || echo SLOWER)) | NOTE: single vCPU shared by sender and receiver (each veth xmit runs in softirq before the next segment) and TCP sends clones: merge ratio and rx_cloned here do not predict the device | dl_on: $(cat $R/t3_dl_on.txt) rx_diverted+=$div gro_delivered+=$del ratio=$ratio (>4) trips+=$tr rx_cloned+=$cl rx_shared+=$sh unclone_fail+=$uf | iperf3 off=$(cat $R/t3_rate_off.txt) on=$(cat $R/t3_rate_on.txt) Mbit/s | cpu iperf off: $(cat $R/cpu_t3_off_iperf.txt) | cpu iperf on: $(cat $R/cpu_t3_on_iperf.txt) | cpu dl off: $(cat $R/cpu_t3_off_dl.txt) ($(sed 's/.*ms=\([0-9]*\).*/\1/' $R/t3_dl_off.txt) ms) | cpu dl on: $(cat $R/cpu_t3_on_dl.txt) ($(sed 's/.*ms=\([0-9]*\).*/\1/' $R/t3_dl_on.txt) ms)"
}

ensure_on() { [ "$(cget enabled)" = 1 ] || setp enabled 1; lease_start; }

# ---------------------------------------------------------------- test 4
snap4() { # counters, NET_RX softirq count, ksoftirqd/0 cpu ticks (utime+stime), uptime
  local n; for n in trips trips_nomerge rx_diverted gro_delivered rx_cloned; do echo "$n=$(cget $n)"; done
  echo "NET_RX=$(awk '$1=="NET_RX:"{print $2}' /proc/softirqs)"
  local k=$(pgrep -x ksoftirqd/0); echo "ksoftirqd_ticks=$(awk '{print $14+$15}' /proc/$k/stat)"
  echo "uptime=$(cut -d' ' -f1 /proc/uptime)"
}
test_4() {
  t_begin 4
  ensure_on
  local want=$(want_sha f20m.bin) i
  mkdir -p /tmp/t4; rm -f /tmp/t4/*
  local pids=""
  snap4 > $R/t4_snap_before.txt
  python3 $G/sample.py 1000 120 $R/t4_persec.tsv 30 > $R/t4_persec_summary.txt &   # evidence: diverted per second vs min_merge_pkts
  local s4=$!
  # per download: curl exit code and received size, then sha256 (file removed after)
  # streamed (no file kept: 50 x 20 MB would not fit the 512 MB guest's tmpfs): body -> fd 3 -> sha256sum,
  # curl -w size -> /tmp/t4/<i>.size, curl exit code -> /tmp/t4/<i>.rc
  for i in $(seq 1 50); do ( exec 4>/tmp/t4/$i.size
    curl -s --max-time 1800 -w '%{size_download}' -o /proc/self/fd/3 http://10.0.0.1:8080/f20m.bin 3>&1 1>&4 | sha256sum | cut -d' ' -f1 > /tmp/t4/$i
    echo ${PIPESTATUS[0]} > /tmp/t4/$i.rc ) & pids="$pids $!"; done
  wait $pids   # only the downloads: a bare wait would also wait for the lease keeper (never ends)
  snap4 > $R/t4_snap_after.txt
  kill $s4 2>/dev/null; wait $s4 2>/dev/null; cat $R/t4_persec_summary.txt
  echo "-- per second: t_ms enabled trips rx_diverted(delta) gro_delivered(delta)"
  awk 'NR>1{printf "   %6.0f en=%s trips=%s div+=%d gro+=%d\n", $1, $2, $3, $5-p5, $6-p6} {p5=$5;p6=$6}' $R/t4_persec.tsv | head -40
  for i in $(seq 1 50); do [ "$(cat /tmp/t4/$i)" = "$want" ] || echo "t4 mismatch #$i: size=$(cat /tmp/t4/$i.size) (want 20971520) curl_exit=$(cat /tmp/t4/$i.rc) sha256=$(cat /tmp/t4/$i)"; done | tee $R/t4_mismatch.txt
  echo "curl exit codes (count code): $(cat /tmp/t4/*.rc | sort | uniq -c | tr '\n' ' ')"
  echo "-- snapshot before/after"; paste -d' ' $R/t4_snap_before.txt $R/t4_snap_after.txt | sed 's/^/   /'
  local ok=0; for i in $(seq 1 50); do [ "$(cat /tmp/t4/$i)" = "$want" ] && ok=$((ok+1)); done
  cat /tmp/t4/* | sort | uniq -c | tee $R/t4_hashes.txt
  local div=$(( $(cget rx_diverted) - $(sed -n 's/^rx_diverted=//p' $R/cnt_4_before.txt) ))
  local tnm=$(( $(cget trips_nomerge) - $(sed -n 's/^trips_nomerge=//p' $R/cnt_4_before.txt) ))
  local v=FAIL; [ $ok = 50 ] && [ $tnm -ge 1 ] && v=PASS
  t_end $v "trips_nomerge+=$tnm (r5: >=1) sha256 match $ok/50 (want $want) rx_diverted+=$div enabled=$(cget enabled)"
}

# ---------------------------------------------------------------- test 4 control (approved addition, outside the brief)
# ctl4 <label>: the same 50 parallel 20 MB downloads; reports stall messages in dmesg (no verdict on the module)
ctl4() {
  local lab=$1 want=$(want_sha f20m.bin) i pids="" ok=0
  $G/dmesg_check.sh start "ctl4_$lab"
  mkdir -p /tmp/c4; rm -f /tmp/c4/*
  for i in $(seq 1 50); do ( curl -s --max-time 1800 http://10.0.0.1:8080/f20m.bin | sha256sum | cut -d' ' -f1 > /tmp/c4/$i ) & pids="$pids $!"; done
  wait $pids
  for i in $(seq 1 50); do [ "$(cat /tmp/c4/$i)" = "$want" ] && ok=$((ok+1)); done
  local m=$(dmesg | awk -v k="G5MARK start ctl4_$lab" 'index($0,k){on=1;next} on')
  local rc=$(echo "$m" | grep -c 'rcu_preempt detected stalls') rt=$(echo "$m" | grep -c 'RT throttling') hr=$(echo "$m" | grep -c 'hrtimer: interrupt took')
  echo "$m" | grep -E 'rcu_preempt|RT throttling|hrtimer' | head -5
  echo "CTRL 4[$lab]: sha256 $ok/50 rcu_preempt_stalls=$rc rt_throttling=$rt hrtimer_interrupt_took=$hr module=$(lsmod | grep -q '^xlite_gro' && echo loaded || echo not-loaded) enabled=$(cget enabled 2>/dev/null || echo -)" | tee -a $S
}

# ---------------------------------------------------------------- r7 tests (new, outside the brief)
# dl50 <tag>: 50 parallel 20 MB downloads, streamed; prints the number that matched (mismatches to stderr)
dl50() {
  local want=$(want_sha f20m.bin) i pids="" ok=0
  mkdir -p /tmp/d50; rm -f /tmp/d50/*
  for i in $(seq 1 50); do ( exec 4>/tmp/d50/$i.size
    curl -s --max-time 1800 -w '%{size_download}' -o /proc/self/fd/3 http://10.0.0.1:8080/f20m.bin 3>&1 1>&4 | sha256sum | cut -d' ' -f1 > /tmp/d50/$i
    echo ${PIPESTATUS[0]} > /tmp/d50/$i.rc ) & pids="$pids $!"; done
  wait $pids
  for i in $(seq 1 50); do [ "$(cat /tmp/d50/$i)" = "$want" ] && ok=$((ok+1)) || echo "$1 mismatch #$i size=$(cat /tmp/d50/$i.size) curl_exit=$(cat /tmp/d50/$i.rc)" >&2; done
  echo "$ok"
}
inhdr() { awk '/^Ip:/{if(!h){for(i=1;i<=NF;i++)if($i=="InHdrErrors")c=i;h=1}else print $c}' /proc/net/snmp; }
ratio() { awk -v a=$1 -v b=$2 'BEGIN{printf "%.2f", b?a/b:0}'; }

# (a) idfix: the sender gives every TCP packet the same IP ID (GRO needs +1); idfix 0 vs 1
test_R7a() {
  t_begin R7a
  setp probe_only 0; setp min_ratio_x10 10; lease_start   # keep diverting while the ratio is measured
  ip netns exec srv tc qdisc add dev veth-srv root handle 1: prio
  ip netns exec srv tc filter add dev veth-srv parent 1: protocol ip prio 1 u32 match ip protocol 6 0xff \
    action pedit munge offset 4 u16 set 0x1234 pipe action csum iph
  tcpdump -n -v -i rmnet_data0 -c 3 'tcp and src host 10.0.0.1' > $R/r7a_ids.txt 2>&1 & local tp=$!
  sleep 2; curl -s -o /dev/null http://10.0.0.1:8080/f20m.bin; wait $tp
  echo "IP IDs seen on rmnet_data0: $(grep -o 'id [0-9]*' $R/r7a_ids.txt | sort | uniq -c | tr '\n' ' ')"
  local x r r0 r1 ok=1 ev="" h0 h1 d
  for x in 0 1; do
    setp idfix $x; setp enabled 1
    cnt $R/r7a_$x.a; h0=$(inhdr)
    d=$(dl - http://10.0.0.1:8080/big500m.bin big500m.bin) || ok=0
    cnt $R/r7a_$x.b; h1=$(inhdr)
    r=$(ratio $(cdelta $R/r7a_$x.a $R/r7a_$x.b rx_diverted) $(cdelta $R/r7a_$x.a $R/r7a_$x.b gro_delivered))
    [ $x = 0 ] && r0=$r || r1=$r
    [ $((h1 - h0)) = 0 ] || ok=0
    ev="$ev | idfix=$x ratio=$r rx_diverted+=$(cdelta $R/r7a_$x.a $R/r7a_$x.b rx_diverted) idfix_rewritten+=$(cdelta $R/r7a_$x.a $R/r7a_$x.b idfix_rewritten) id_fixed+=$(cdelta $R/r7a_$x.a $R/r7a_$x.b id_fixed) id_jump+=$(cdelta $R/r7a_$x.a $R/r7a_$x.b id_jump) InHdrErrors+=$((h1 - h0)) $(echo "$d" | grep -o 'ms=[0-9]* Mbit/s=[0-9]* [A-Z]*')"
  done
  setp min_ratio_x10 20
  local n50; n50=$(dl50 R7a); echo "50 x 20 MB, idfix=1, other params default: $n50/50"
  ip netns exec srv tc qdisc del dev veth-srv root; setp idfix 0
  local hi=$(awk -v a=$r1 -v b=$r0 'BEGIN{print (a >= b*1.2 && a > b)?1:0}')
  local v=FAIL; [ $ok = 1 ] && [ $hi = 1 ] && [ "$n50" = 50 ] && v=PASS
  t_end $v "constant sender IP ID 0x1234 (tc pedit+csum): ratio idfix0=$r0 idfix1=$r1 (need >= +20%) sha50=$n50/50$ev"
}

# R7a controls (approved addition): the same load as R7a (tc pedit+csum on the sender, 2 x 500 MB
# then 50 x 20 MB) with the module absent, or loaded with enabled=0; counts the stall lines
ctl7a() {
  local lab=$1 d n50 ok=0
  $G/dmesg_check.sh start "ctl7a_$lab"
  ip netns exec srv tc qdisc add dev veth-srv root handle 1: prio
  ip netns exec srv tc filter add dev veth-srv parent 1: protocol ip prio 1 u32 match ip protocol 6 0xff \
    action pedit munge offset 4 u16 set 0x1234 pipe action csum iph
  for i in 1 2; do d=$(dl - http://10.0.0.1:8080/big500m.bin big500m.bin) && ok=$((ok+1)); echo "$d" | grep -o 'ms=[0-9]* Mbit/s=[0-9]* [A-Z]*'; done
  n50=$(dl50 ctl7a_$lab)
  ip netns exec srv tc qdisc del dev veth-srv root
  local m=$(dmesg | awk -v k="G5MARK start ctl7a_$lab" 'index($0,k){on=1;next} on')
  local rc=$(echo "$m" | grep -c 'rcu_preempt detected stalls') rt=$(echo "$m" | grep -c 'RT throttling') hr=$(echo "$m" | grep -c 'hrtimer: interrupt took')
  echo "$m" | grep -E 'rcu_preempt|RT throttling|hrtimer' | head -5
  echo "CTRL 7a[$lab]: big500m $ok/2 sha50=$n50/50 rcu_preempt_stalls=$rc rt_throttling=$rt hrtimer_interrupt_took=$hr module=$(lsmod | grep -q '^xlite_gro' && echo loaded || echo not-loaded) enabled=$(cget enabled 2>/dev/null || echo -)" | tee -a $S
}

# (b) hold_us=200 + flow sort, 8 interleaved flows, ping p99 during the load
r7b_run() { # r7b_run <label>: 60 s of 8 parallel 20 MB loops + 60 pings; prints "ratio ok n p99 ..."
  local i pids="" te=$(( $(date +%s) + 60 ))
  rm -f /tmp/r7b_$1_*; cnt $R/r7b_$1.a
  for i in 1 2 3 4 5 6 7 8; do ( while [ $(date +%s) -lt $te ]; do
      curl -s --max-time 120 -o /tmp/r7b_$1_$i.bin http://10.0.0.1:8080/f20m.bin; rc=$?
      echo "$(sha256sum < /tmp/r7b_$1_$i.bin | cut -d' ' -f1) $(stat -c %s /tmp/r7b_$1_$i.bin 2>/dev/null || echo 0) rc=$rc" >> /tmp/r7b_$1_$i
      rm -f /tmp/r7b_$1_$i.bin; done ) & pids="$pids $!"; done
  busybox ping -c 60 10.0.0.1 > $R/r7b_ping_$1.txt 2>&1
  wait $pids
  cnt $R/r7b_$1.b
  cat /tmp/r7b_$1_? > $R/r7b_list_$1.txt
  # want must be set in its own statement: in one "local a=.. b=$(..$a..)" line $a is still empty
  local want; want=$(want_sha f20m.bin)
  local n=$(wc -l < $R/r7b_list_$1.txt) ok=$(grep -c "^$want 20971520 rc=0\$" $R/r7b_list_$1.txt)
  grep -v "^$want 20971520 rc=0\$" $R/r7b_list_$1.txt | head -3 | sed "s/^/  r7b $1 bad: /" >&2
  local p99=$(sed -n 's/.*time=\([0-9.]*\) ms.*/\1/p' $R/r7b_ping_$1.txt | sort -n | awk '{a[NR]=$1} END{i=int(NR*0.99+0.999); if(i<1)i=1; print a[i]+0}')
  echo "$(ratio $(cdelta $R/r7b_$1.a $R/r7b_$1.b rx_diverted) $(cdelta $R/r7b_$1.a $R/r7b_$1.b gro_delivered)) $ok $n $p99 trips+=$(cdelta $R/r7b_$1.a $R/r7b_$1.b trips) batch_n+=$(cdelta $R/r7b_$1.a $R/r7b_$1.b batch_n) batch_sum+=$(cdelta $R/r7b_$1.a $R/r7b_$1.b batch_sum) flows_max=$(cget flows_max)"
}
r7b_idle() { busybox ping -c 30 -i 0.2 10.0.0.1 2>&1 | sed -n 's/.*time=\([0-9.]*\) ms.*/\1/p' | sort -n | awk '{a[NR]=$1} END{i=int(NR*0.99+0.999); if(i<1)i=1; print a[i]+0}'; }
test_R7b() {
  t_begin R7b
  setp probe_only 0; setp min_ratio_x10 10; setp enabled 1; lease_start
  local i0 i1; i0=$(r7b_idle); setp hold_us 200; setp hold_pkts 32; i1=$(r7b_idle); setp hold_us 0
  echo "idle ping p99 (no load): hold off=${i0}ms hold 200=${i1}ms"
  setp hold_us 0; local off; off=$(r7b_run off); echo "hold off: $off"
  setp hold_us 200; setp hold_pkts 32; local on; on=$(r7b_run on); echo "hold 200: $on"
  setp hold_us 0; setp min_ratio_x10 20
  for f in off on; do echo "r7b list $f (sha size rc), first 3 of $(wc -l < $R/r7b_list_$f.txt):"; head -3 $R/r7b_list_$f.txt; done
  set -- $off; local r0=$1 ok0=$2 n0=$3 p0=$4; set -- $on; local r1=$1 ok1=$2 n1=$3 p1=$4
  local good=$(awk -v r0=$r0 -v r1=$r1 -v p0=$p0 -v p1=$p1 'BEGIN{print (r1 > r0 && p1 - p0 < 2.0)?1:0}')
  local v=FAIL; [ $good = 1 ] && [ $ok0 = $n0 ] && [ $ok1 = $n1 ] && [ $n1 -gt 0 ] && v=PASS
  t_end $v "8 flows 60 s: hold off ratio=$r0 sha=$ok0/$n0 ping_p99=${p0}ms | hold_us=200 ratio=$r1 sha=$ok1/$n1 ping_p99=${p1}ms (limit +2 ms) | idle p99 off=${i0}ms on=${i1}ms | off: $off | on: $on"
}

# (c) poll_overrun_n=3 under the test 4 load
test_R7c() {
  t_begin R7c
  setp probe_only 0; setp poll_overrun_n 3; setp enabled 1; lease_start
  local n50; n50=$(dl50 R7c)
  local tr=$(( $(cget trips) - $(sed -n 's/^trips=//p' $R/cnt_R7c_before.txt) ))
  local po=$(( $(cget poll_overruns) - $(sed -n 's/^poll_overruns=//p' $R/cnt_R7c_before.txt) ))
  setp poll_overrun_n 1
  local v=FAIL; [ "$n50" = 50 ] && v=PASS
  DMESG_OK_IF_TRIP=1 t_end $v "sha50=$n50/50 trips+=$tr poll_overruns+=$po trips_nomerge=$(cget trips_nomerge)"
}

# ---------------------------------------------------------------- r8: pshfix
tcpcsum() { awk '/^Tcp:/{if(!h){for(i=1;i<=NF;i++)if($i=="InCsumErrors")c=i;h=1}else print (c?$c:0)}' /proc/net/snmp; }
# sender: PSH set (tc pedit flags 0x10 -> 0x18 + csum tcp) on pure-ACK data segments from :8080
# whose seq has bit 11 set: about every 2nd segment (1448-byte segments)
r8_tc_on() {
  ip netns exec srv tc qdisc add dev veth-srv root handle 1: prio
  ip netns exec srv tc filter add dev veth-srv parent 1: protocol ip prio 1 u32 \
    match ip protocol 6 0xff match ip sport 8080 0xffff match u8 0x10 0xff at 33 match u32 0x00000800 0x00000800 at 24 \
    action pedit munge offset 33 u8 set 0x18 pipe action csum tcp
}
test_R8() {
  t_begin R8
  setp probe_only 0; setp min_ratio_x10 10; setp hold_pkts 32; lease_start
  r8_tc_on
  local hu x tag r d ok=1 ev="" c0 c1 h0 h1 R00 R01 R20 R21 frac
  for hu in 0 200; do for x in 0 1; do
    tag=h${hu}_p$x; setp hold_us $hu; setp pshfix $x; setp enabled 1
    cnt $R/r8_$tag.a; c0=$(tcpcsum); h0=$(inhdr)
    d=$(dl - http://10.0.0.1:8080/big500m.bin big500m.bin) || ok=0
    cnt $R/r8_$tag.b; c1=$(tcpcsum); h1=$(inhdr)
    [ $((c1 - c0)) = 0 ] && [ $((h1 - h0)) = 0 ] || ok=0
    r=$(ratio $(cdelta $R/r8_$tag.a $R/r8_$tag.b rx_diverted) $(cdelta $R/r8_$tag.a $R/r8_$tag.b gro_delivered))
    eval R$([ $hu = 0 ] && echo 0 || echo 2)$x=$r
    frac=$(awk -v p=$(cdelta $R/r8_$tag.a $R/r8_$tag.b psh_set) -v e=$(cdelta $R/r8_$tag.a $R/r8_$tag.b probe_eligible) 'BEGIN{if(e>0)printf "%.0f",p*100/e; else print 0}')
    ev="$ev | hold=$hu pshfix=$x ratio=$r psh=${frac}% psh_cleared+=$(cdelta $R/r8_$tag.a $R/r8_$tag.b psh_cleared) InCsumErrors+=$((c1 - c0)) InHdrErrors+=$((h1 - h0)) $(echo "$d" | grep -o 'ms=[0-9]* Mbit/s=[0-9]* [A-Z]*')"
  done; done
  setp hold_us 0; setp min_ratio_x10 20
  local c2=$(tcpcsum) n50; n50=$(dl50 R8); echo "50 x 20 MB, pshfix=1, other params default: $n50/50"
  [ $(( $(tcpcsum) - c2 )) = 0 ] || ok=0
  ip netns exec srv tc qdisc del dev veth-srv root; setp pshfix 0
  local hi=$(awk -v a=$R01 -v b=$R00 -v c=$R21 -v d=$R20 'BEGIN{if(a>b && c>d)print 1; else print 0}')
  local v=FAIL; [ $ok = 1 ] && [ $hi = 1 ] && [ "$n50" = 50 ] && v=PASS
  t_end $v "sender PSH on ~every 2nd segment: ratio hold0 pshfix0=$R00 pshfix1=$R01 | hold200 pshfix0=$R20 pshfix1=$R21 | sha50=$n50/50$ev"
}

# ---------------------------------------------------------------- test 5
test_5() {
  t_begin 5
  ensure_on
  local d; d=$(dl - https://10.0.0.1:8443/big500m.bin big500m.bin); local m=$?; echo "$d"
  local div=$(( $(cget rx_diverted) - $(sed -n 's/^rx_diverted=//p' $R/cnt_5_before.txt) ))
  local v=FAIL; [ $m = 0 ] && v=PASS
  t_end $v "HTTPS $d rx_diverted+=$div"
}

# ---------------------------------------------------------------- test 6
test_6() {
  t_begin 6
  ensure_on
  iptables -t nat -S POSTROUTING; iptables -t mangle -S POSTROUTING; ethtool -k veth-rtr | grep -E '^(tcp-segmentation-offload|scatter-gather|generic-segmentation-offload):'
  ip netns exec lan tcpdump -n -v -i veth-lan -c 50 'tcp and src host 10.0.0.1' > $R/t6_tcpdump.txt 2>&1 &
  local tp=$!; sleep 3
  local d; d=$(dl lan http://10.0.0.1:8080/big1g.bin big1g.bin); local m=$?; echo "$d"
  kill $tp 2>/dev/null; wait $tp 2>/dev/null
  head -12 $R/t6_tcpdump.txt
  local n65=$(grep -c 'ttl 65' $R/t6_tcpdump.txt) nall=$(grep -c ' ttl ' $R/t6_tcpdump.txt)
  local div=$(( $(cget rx_diverted) - $(sed -n 's/^rx_diverted=//p' $R/cnt_6_before.txt) ))
  local del=$(( $(cget gro_delivered) - $(sed -n 's/^gro_delivered=//p' $R/cnt_6_before.txt) ))
  local v=FAIL; [ $m = 0 ] && [ $n65 -gt 0 ] && [ $n65 = $nall ] && v=PASS
  t_end $v "lan via NAT: $d TTL65 $n65/$nall packets rx_diverted+=$div gro_delivered+=$del"
}

# ---------------------------------------------------------------- test 7
test_7() {
  t_begin 7
  setp enabled 0; lease_start
  # baseline: after a warm-up download, module loaded, enabled=0, no load
  dl - http://10.0.0.1:8080/f20m.bin f20m.bin; sleep 5; sync; echo 2 > /proc/sys/vm/drop_caches
  $G/slab_snapshot.sh > $R/t7_slab_base.txt
  # continuous download from root ns and from ns lan
  ( while :; do curl -s -o /dev/null http://10.0.0.1:8080/big1g.bin; done ) & local l1=$!
  ( while :; do ip netns exec lan curl -s -o /dev/null http://10.0.0.1:8080/big1g.bin; done ) & local l2=$!
  local end=$(( $(date +%s) + ${T7_SECS:-600} )) n=0 err=0
  while [ $(date +%s) -lt $end ]; do
    echo 1 > $P/enabled || err=$((err+1)); sleep 0.1
    echo 0 > $P/enabled || err=$((err+1)); sleep 0.1
    n=$((n+2))
  done
  kill $l1 $l2; pkill -f 'curl -s -o /dev/null' ; wait $l1 $l2 2>/dev/null
  echo "toggles=$n write_errors=$err"
  sleep 10
  local cmp; cmp=$(slab_settle_cmp $R/t7_slab_base.txt $R/t7_slab_after.txt 5); local sc=$?
  echo "$cmp"; paste $R/t7_slab_base.txt $R/t7_slab_after.txt
  local d; d=$(dl - http://10.0.0.1:8080/f20m.bin f20m.bin); local m=$?
  local v=FAIL; [ $sc = 0 ] && [ $err = 0 ] && [ $m = 0 ] && v=PASS
  t_end $v "toggles=$n (${T7_SECS:-600} s, 100 ms) write_errors=$err slab: $cmp | after: $d"
}

# ---------------------------------------------------------------- test 8
test_8() {
  t_begin 8
  setp probe_only 0; setp lease_ms 15000; setp min_ratio_x10 10   # r5 no-merge trip off: test 8 measures the lease only
  setp enabled 1; lease_start
  ( while :; do curl -s -o /dev/null http://10.0.0.1:8080/big1g.bin; done ) & local l1=$!
  sleep 3
  lease_stop                 # the only place the keeper is stopped on purpose
  echo 1 > $P/renew; local t0=$(now_ms)
  python3 $G/sample.py 100 30 $R/t8_samples.tsv 1 | tee $R/t8_sample_summary.txt
  local t1=$(now_ms)
  local trip=$(sed -n 's/^trip_ms=//p' $R/t8_sample_summary.txt)
  local div1=$(cget rx_diverted); sleep 3; local div2=$(cget rx_diverted)
  local d; d=$(dl - http://10.0.0.1:8080/f20m.bin f20m.bin); local m=$?
  kill $l1; pkill -f 'curl -s -o /dev/null'; wait $l1 2>/dev/null
  local le=$(( $(cget lease_expired) - $(sed -n 's/^lease_expired=//p' $R/cnt_8_before.txt) ))
  # time from the last renew to enabled reading 0 (sampler starts right after the renew)
  local lim=$((15000 + 1000))
  local ok=$(awk -v t=$trip -v l=$lim 'BEGIN{print (t!="none" && t+0<=l)?1:0}')
  local v=FAIL; [ $ok = 1 ] && [ $le = 1 ] && [ $m = 0 ] && [ "$(cget enabled)" = 0 ] && v=PASS
  setp min_ratio_x10 20
  t_end $v "renew->enabled=0 after ${trip} ms (limit $lim) lease_expired+=$le rx_diverted after expiry $div1->$div2 (frozen) traffic: $d"
  setp enabled 1; lease_start
}

# ---------------------------------------------------------------- test 9 (+F5)
trip_try() { # trip_try <param> <value>
  ( while :; do curl -s -o /dev/null http://10.0.0.1:8080/big1g.bin; done ) & local l1=$!
  ( while :; do ip netns exec lan curl -s -o /dev/null http://10.0.0.1:8080/big1g.bin; done ) & local l2=$!
  setp enabled 1; lease_start; sleep 3
  python3 $G/sample.py 10 60 $R/t9_samples_$1.tsv 2 > $R/t9_summary_$1.txt & local sp=$!
  sleep 1; setp $1 $2
  wait $sp; cat $R/t9_summary_$1.txt
  local d; d=$(dl - http://10.0.0.1:8080/f20m.bin f20m.bin); echo "traffic after trip: $d" | tee $R/t9_after_$1.txt
  kill $l1 $l2; pkill -f 'curl -s -o /dev/null'; wait $l1 $l2 2>/dev/null
}
test_9() {
  t_begin 9
  setp probe_only 0; setp enabled 0; setp max_queue 512; setp max_poll_us 5000; setp min_ratio_x10 10   # r5 no-merge off: test 9 measures max_queue/max_poll_us
  local how=max_queue
  trip_try max_queue 16
  if [ "$(sed -n 's/^trip_ms=//p' $R/t9_summary_max_queue.txt)" = none ]; then
    echo "max_queue=16 did not trip: trying max_poll_us=100"; how=max_poll_us
    setp max_queue 512; trip_try max_poll_us 100
  fi
  local tr=$(( $(cget trips) - $(sed -n 's/^trips=//p' $R/cnt_9_before.txt) ))
  local trip=$(sed -n 's/^trip_ms=//p' $R/t9_summary_$how.txt) f5=$(sed -n 's/^f5_ms=//p' $R/t9_summary_$how.txt)
  local en=$(cget enabled)
  setp max_queue 512; setp max_poll_us 5000; setp min_ratio_x10 20
  local v=FAIL; [ "$trip" != none ] && [ $tr -ge 1 ] && [ "$en" = 0 ] && grep -q ' MATCH$' $R/t9_after_$how.txt && v=PASS
  echo "F5: trip -> rx_diverted stops growing: ${f5} ms (10 ms sampling)" | tee $R/F5.txt
  t_end $v "trip by $how: enabled=$en trips+=$tr F5=${f5}ms $(cat $R/t9_after_$how.txt)"
  setp enabled 1
}

# ---------------------------------------------------------------- F2
test_F2() {
  t_begin F2
  setp probe_only 0; lease_start
  local i dd=0
  for i in $(seq 1 ${F2_ROUNDS:-20}); do
    setp enabled 1 >/dev/null
    ip netns exec lan iperf3 -c 10.0.0.1 -R -P 4 -t 3 >/dev/null 2>&1 & local p1=$!
    curl -s -o /dev/null --max-time 3 http://10.0.0.1:8080/big1g.bin & local p2=$!
    sleep 1.5
    local q0=$(cget dropped_detach)
    echo 0 > $P/enabled
    local q1=$(cget dropped_detach); dd=$((dd + q1 - q0))
    wait $p1 $p2
  done
  local tot=$(( $(cget dropped_detach) - $(sed -n 's/^dropped_detach=//p' $R/cnt_F2_before.txt) ))
  local div=$(( $(cget rx_diverted) - $(sed -n 's/^rx_diverted=//p' $R/cnt_F2_before.txt) ))
  local v=FAIL; [ $tot = 0 ] && [ $div -gt 0 ] && v=PASS
  t_end $v "${F2_ROUNDS:-20} rounds of burst then enabled=0: dropped_detach+=$tot rx_diverted+=$div"
  setp enabled 1
}

# ---------------------------------------------------------------- test 10
test_10() {
  t_begin 10
  local out; out=$(rmmod xlite_gro 2>&1); local rc=$?
  echo "rmmod exit=$rc: $out"
  lsmod | grep '^xlite_gro' | tee $R/t10_lsmod.txt
  local v=FAIL; [ $rc != 0 ] && echo "$out" | grep -q 'Device or resource busy' && [ -s $R/t10_lsmod.txt ] && v=PASS
  t_end $v "rmmod exit=$rc [$out] still listed: $(cat $R/t10_lsmod.txt | awk '{print $1}')"
}

# ---------------------------------------------------------------- test 10a (fresh boot, module not loaded)
test_10a() {
  t_begin 10a
  local v=PASS ev="" k
  for k in corrupt_ip_rcv corrupt_napi_gro_receive wrong_config wrong_release; do
    local f=$G/mod/$k/xlite_gro.ko
    $G/dmesg_check.sh start "10a_$k"
    local out; out=$(insmod $f 2>&1); local rc=$?
    local msg=$(dmesg | awk -v m="G5MARK start 10a_$k" 'index($0,m){on=1;next} on' | grep 'xlite_gro' | tail -2 | tr '\n' ' ')
    local x=absent; ip link show xgro0 >/dev/null 2>&1 && x=PRESENT
    local l=no; lsmod | grep -q '^xlite_gro' && l=yes
    echo "$k: sha256=$(sha256sum $f | cut -c1-16) insmod exit=$rc [$out] dmesg=[$msg] xgro0=$x loaded=$l"
    local need; case $k in corrupt_ip_rcv) need='refused, kernel function ip_rcv is different';; corrupt_napi_gro_receive) need='refused, kernel function napi_gro_receive is different';; wrong_config) need='refused, a kernel option that changes the structs is different';; wrong_release) need='refused, kernel release 3.18.31 is not 3.18.32';; esac
    if [ $rc = 0 ] || ! echo "$out" | grep -qE 'Exec format error|Invalid module format' || ! echo "$msg" | grep -q "$need" || [ $x = PRESENT ] || [ $l = yes ]; then v=FAIL; fi
    ev="$ev | $k: rc=$rc [$out] dmesg=[$msg] xgro0=$x"
  done
  # extra (brief 6): enabled cannot be set at insmod
  local out; out=$(insmod $KO enabled=1 2>&1); local rc=$?
  local x=absent; ip link show xgro0 >/dev/null 2>&1 && x=PRESENT
  echo "extra: insmod good ko enabled=1 -> exit=$rc [$out] xgro0=$x"
  lsmod | grep -q '^xlite_gro' && echo "WARNING: good module loaded by the extra check"
  ev="$ev | extra insmod enabled=1: rc=$rc [$out] xgro0=$x"
  # another uname -v but the same code: has to load, and say so. Last, because it stays loaded.
  out=$(insmod $G/mod/other_version/xlite_gro.ko 2>&1); rc=$?
  local msg; msg=$(dmesg | grep 'xlite_gro: kernel check passed' | tail -1); x=absent; ip link show xgro0 >/dev/null 2>&1 && x=present
  [ $rc = 0 ] && [ $x = present ] && echo "$msg" | grep -q 'not the reference kernel, but the same code' || v=FAIL
  t_end $v "$ev | other_version: rc=$rc [$out] dmesg=[$msg] xgro0=$x"
}

# ---------------------------------------------------------------- test 12
cycles() { # cycles <n> <label>: delete and recreate rmnet_data0, n times; prints max del ms
  local n=$1 i t0 dt max=0 slow=0 fail=0
  for i in $(seq 1 $n); do
    t0=$(now_ms); ip link del rmnet_data0 || fail=$((fail+1)); dt=$(( $(now_ms) - t0 ))
    [ $dt -gt $max ] && max=$dt; [ $dt -ge 1000 ] && slow=$((slow+1))
    echo "$2 $i del_ms=$dt" >> $R/t12_cycles.txt
    topo_rmnet || fail=$((fail+1))
    sleep 0.2
  done
  echo "max_del_ms=$max slow=$slow fail=$fail"
}
test_12() {
  t_begin 12
  setp probe_only 0; setp enabled 1; lease_start; : > $R/t12_cycles.txt
  dl - http://10.0.0.1:8080/f20m.bin f20m.bin; sleep 3; sync; echo 2 > /proc/sys/vm/drop_caches
  $G/slab_snapshot.sh > $R/t12_slab_base.txt
  ( while :; do curl -s -o /dev/null --max-time 5 http://10.0.0.1:8080/big1g.bin; done ) & local l1=$!
  ( while :; do ip netns exec lan curl -s -o /dev/null --max-time 5 http://10.0.0.1:8080/big1g.bin; done ) & local l2=$!
  cnt $R/t12_a.txt
  local r1; r1=$(cycles ${T12_N:-100} on); echo "enabled=1: $r1"
  cnt $R/t12_b.txt
  setp enabled 0
  cnt $R/t12_c.txt
  local r2; r2=$(cycles ${T12_N:-100} off); echo "enabled=0: $r2"
  cnt $R/t12_d.txt
  kill $l1 $l2; pkill -f 'curl -s -o /dev/null'; wait $l1 $l2 2>/dev/null
  local N=${T12_N:-100}
  local a1=$(cdelta $R/t12_a.txt $R/t12_b.txt attach) d1=$(cdelta $R/t12_a.txt $R/t12_b.txt detach) f1=$(cdelta $R/t12_a.txt $R/t12_b.txt attach_fail)
  local a2=$(cdelta $R/t12_c.txt $R/t12_d.txt attach) d2=$(cdelta $R/t12_c.txt $R/t12_d.txt detach) f2=$(cdelta $R/t12_c.txt $R/t12_d.txt attach_fail)
  local dx=$(cdelta $R/t12_b.txt $R/t12_c.txt detach)
  local free=$(dmesg | awk '/G5MARK start t12/{on=1;next} on' | grep -c 'to become free')
  sleep 10
  local cmp; cmp=$(slab_settle_cmp $R/t12_slab_base.txt $R/t12_slab_after.txt 5); local sc=$?
  echo "$cmp"
  local ok=1
  echo "$r1 $r2" | grep -q 'slow=0 fail=0 .*slow=0 fail=0' || ok=0
  [ $a1 = $N ] && [ $d1 = $N ] && [ $f1 = 0 ] && [ $a2 = 0 ] && [ $d2 = 0 ] && [ $f2 = 0 ] && [ $dx = 1 ] || ok=0
  [ $free = 0 ] && [ $sc = 0 ] || ok=0
  local v=FAIL; [ $ok = 1 ] && v=PASS
  t_end $v "enabled=1 x$N: $r1 attach+=$a1 detach+=$d1 attach_fail+=$f1 | enable->0 detach+=$dx | enabled=0 x$N: $r2 attach+=$a2 detach+=$d2 attach_fail+=$f2 | 'to become free' lines=$free | slab: $cmp"
}

# ---------------------------------------------------------------- test 13 (fresh boot, rmnet_data0 absent)
test_13() {
  t_begin 13
  ip link show rmnet_data0 2>&1 | head -1
  insmod $KO; echo "insmod exit=$?"
  setp enabled 1; lease_start
  local a0=$(cget attach); echo "attach before rmnet_data0 exists: $a0"
  topo_rmnet; echo "rmnet_data0 created"
  # HTTP server binds 10.0.0.1, which exists only now: start servers and wait until they answer
  $G/servers.sh 2>&1 | tee $R/servers.txt
  sleep 1; local a1=$(cget attach)
  local div0=$(cget rx_diverted)
  local d; d=$(dl - http://10.0.0.1:8080/f20m.bin f20m.bin); local m=$?; echo "$d"
  local div1=$(cget rx_diverted)
  local v=FAIL; [ "$a0" = 0 ] && [ "$a1" = 1 ] && [ $div1 -gt $div0 ] && [ $m = 0 ] && v=PASS
  t_end $v "attach before=$a0 after creation=$a1 rx_diverted $div0->$div1 enabled=$(cget enabled) $d"
}

# ---------------------------------------------------------------- C2
test_C2() {
  t_begin C2
  setp probe_only 0; lease_start
  local i e out=""
  : > $R/C2.txt
  for i in 1 2 3; do for e in 0 1; do
    setp enabled $e >/dev/null; [ $e = 1 ] && lease_start
    $G/cpu_snapshot.sh > $R/c2_a.txt
    local rate=$(iperf lan ${C2_SECS:-60} $R/c2_${e}_$i.json)
    $G/cpu_snapshot.sh > $R/c2_b.txt
    local c=$($G/cpu_snapshot.sh diff $R/c2_a.txt $R/c2_b.txt)
    local mbit=$(python3 -c "import json,sys;d=json.load(open(sys.argv[1]));print('%.0f'%(d['end']['sum_received']['bytes']*8/1e6))" $R/c2_${e}_$i.json 2>/dev/null || echo 0)
    echo "run=$i enabled=$e Mbit/s=$rate Mbit=$mbit $c" | tee -a $R/C2.txt
  done; done
  python3 - $R/C2.txt <<'PY' | tee $R/C2_summary.txt
import sys,re,collections
acc=collections.defaultdict(lambda: collections.Counter())
for l in open(sys.argv[1]):
    d=dict(kv.split('=') for kv in l.split() if '=' in kv)
    e=d['enabled']; mb=float(d['Mbit'])
    for k in ('user','sys','softirq','idle'): acc[e][k]+=int(d[k])
    acc[e]['Mbit']+=mb; acc[e]['rate']+=float(d['Mbit/s']); acc[e]['n']+=1
for e in ('0','1'):
    a=acc[e]; mb=a['Mbit'] or 1
    print("enabled=%s avg_Mbit/s=%.1f jiffies_per_Gbit: user=%.1f sys=%.1f softirq=%.1f busy=%.1f" % (e, a['rate']/a['n'], a['user']/mb*1000, a['sys']/mb*1000, a['softirq']/mb*1000, (a['user']+a['sys']+a['softirq'])/mb*1000))
b0=(acc['0']['user']+acc['0']['sys']+acc['0']['softirq'])/(acc['0']['Mbit'] or 1)
b1=(acc['1']['user']+acc['1']['sys']+acc['1']['softirq'])/(acc['1']['Mbit'] or 1)
print("busy per Mbit enabled=1 vs 0: %+.1f%% (%s)" % ((b1/b0-1)*100 if b0 else 0, "REGRESSION" if b1>b0 else "improvement or equal"))
PY
  local div=$(( $(cget rx_diverted) - $(sed -n 's/^rx_diverted=//p' $R/cnt_C2_before.txt) ))
  # C2 is a measurement: PASS means it ran completely (6 runs with data); a regression is reported in the evidence
  local runs=$(grep -c 'Mbit=[1-9]' $R/C2.txt)
  local v=FAIL; [ $runs = 6 ] && v=PASS
  t_end $v "runs=$runs/6 rx_diverted+=$div | $(tr '\n' '|' < $R/C2_summary.txt)"
}

# ---------------------------------------------------------------- test 11 (this boot)
test_11() {
  $G/dmesg_check.sh check boot > $R/dmesg_check_boot.txt; local rc=$?
  cat $R/dmesg_check_boot.txt
  dmesg > $R/dmesg_boot.txt
  local v=PASS; [ $rc = 0 ] || v=FAIL
  echo "TEST 11[$GROUP]: $v (dmesg scan over the whole boot: $(head -1 $R/dmesg_check_boot.txt))" | tee -a $S
}

run_tests() { local t; for t in "$@"; do done_already $t || test_$t; done; }
case $GRP in
  A)   setup_net; run_tests 0 1 2 3 4 5 10 ;;
  B)   setup_net; run_tests 0 6 8 9 F2 ;;
  C)   setup_net; run_tests 0 7 ;;
  D)   setup_net; run_tests 0 12 ;;
  E)   setup_net; run_tests 0 C2 ;;
  X10a) setup_net; run_tests 10a ;;
  T4X) setup_net; run_tests 0 4 ;;
  R7) setup_net; run_tests 0 R7b R7a R7c ;;
  R7AC) setup_net; ctl7a nomod; insmod $KO; echo "insmod exit=$?"; ctl7a loaded_enabled0; run_tests R7a ;;
  R8) setup_net; run_tests 0 R8 ;;
  A34) setup_net; run_tests 0 3 4 ;;
  T4C) setup_net; ctl4 nomod; insmod $KO; echo "insmod exit=$?"; ctl4 loaded_enabled0 ;;
  X13) NO_RMNET=1 setup_net; run_tests 13 ;;
  R10Q) r10_setup; run_tests Q XTRIP ;;
  R10A) r10_setup; run_tests MA MB ;;
  R10C) r10_setup; run_tests MC MD ;;
  R10E) r10_setup; run_tests ME XLAN XBR ;;
  R10X) r10_setup; run_tests XNOSG XHOLD XTOG ;;
  R10F) r10_setup; run_tests FCK FCOR FUNP FALLOC XTRIP XGEN ;;
  R10M) r10_setup; run_tests MEM ;;
  R10H?*) r10_setup; test_hunt ${GRP#R10H} ;;   # hang hunt, fake_rmnet topology
  HV?*) setup_net; test_hunt ${GRP#HV} ;;       # hang hunt, veth topology without fake_rmnet
  R10?*) r10_setup; run_tests ${GRP#R10} ;;   # one test per boot, e.g. R10MA, R10FCOR
  smoke) setup_net; T7_SECS=20 T12_N=5 F2_ROUNDS=3 C2_SECS=10 run_tests 0 1 3 8 9 F2 10 7 12 C2 ;;
  *) echo "unknown group [$GROUP]" ;;
esac
test_11
lease_stop
echo "guest group $GROUP total: $(( $(date +%s) - T0 ))s" | tee -a $R/times.txt
echo "## SUMMARY ($GROUP)"; cat $S
grep -q 'FAIL' $S && echo "PHASE2[$GROUP]: FAIL" || echo "PHASE2[$GROUP]: PASS"
echo "=== G5 END ==="
sync
