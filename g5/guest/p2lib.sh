#!/bin/bash
# G5 phase 2 helpers (sourced by run_p2.sh). Guest only.
G=/opt/g5; R=$G/results/p2; mkdir -p $R
P=/sys/module/xlite_gro/parameters
KO=$G/mod/xlite_gro.ko
S=$R/summary.txt; touch $S
now_ms() { echo $(( ${EPOCHREALTIME/./} / 1000 )); }

# counters: cnt <file>  -> name=value lines (params.sh)
cnt() { $G/params.sh > "$1"; }
cget() { cat $P/$1 2>/dev/null; }
# cdelta <before> <after> <name>
cdelta() { echo $(( $(sed -n "s/^$3=//p" "$2") - $(sed -n "s/^$3=//p" "$1") )); }

# result line: res <id> PASS|FAIL <evidence...>  (also marks the test done for resume)
res() { local id=$1; shift; echo "TEST $id: $*" | tee -a $S; echo "$*" > $R/done_$id; }
done_already() { [ -f $R/done_$1 ] && { echo "TEST $1: (done in an earlier boot) $(cat $R/done_$1)"; return 0; }; return 1; }

# test wrapper: begin/end around each test, dmesg check decides together with the test verdict
t_begin() { TID=$1; TS=$(date +%s); echo; echo "######## TEST $TID begin $(date -u +%T)"; $G/dmesg_check.sh start "t$TID"; cnt $R/cnt_${TID}_before.txt; $G/slab_snapshot.sh > $R/slab_${TID}_before.txt; }
# t_end <PASS|FAIL> <evidence>
t_end() {
  local v=$1; shift
  cnt $R/cnt_${TID}_after.txt; $G/slab_snapshot.sh > $R/slab_${TID}_after.txt
  if ! $G/dmesg_check.sh check "t$TID" > $R/dmesg_check_$TID.txt; then
    if [ -n "$DMESG_OK_IF_TRIP" ] && [ "$(( $(cget trips) - $(sed -n 's/^trips=//p' $R/cnt_${TID}_before.txt) ))" -ge 1 ]; then
      echo "dmesg lines present but the module tripped (R7c rule: 'or trips cleanly')"
    else v=FAIL; fi
  fi
  cat $R/dmesg_check_$TID.txt
  echo "-- counters before/after ($TID)"; paste -d' ' $R/cnt_${TID}_before.txt $R/cnt_${TID}_after.txt | sed 's/^/   /'
  res "$TID" "$v $* [$(head -1 $R/dmesg_check_$TID.txt)] secs=$(( $(date +%s) - TS ))"
}

want_sha() { grep " $1\$" /srv/g5/SHA256SUMS | cut -d' ' -f1; }
# dl <ns|-> <url> <file> -> prints "file=.. want=.. got=.. secs=.. Mbit/s=.. MATCH|MISMATCH"; rc 0 on match
dl() {
  local ns=$1 url=$2 f=$3 want got t0 dt sz pre=""
  [ "$ns" = - ] || pre="ip netns exec $ns"
  want=$(want_sha $f); t0=$(now_ms)
  got=$($pre curl -sk --max-time 3000 "$url" | sha256sum | cut -d' ' -f1)
  dt=$(( $(now_ms) - t0 )); [ $dt -gt 0 ] || dt=1; sz=$(stat -c %s /srv/g5/$f)
  local m=MISMATCH; [ "$want" = "$got" ] && m=MATCH
  echo "file=$f ns=$ns want=$want got=$got ms=$dt Mbit/s=$(( sz * 8 / dt / 1000 )) $m"
  [ $m = MATCH ]
}

LEASE_PID=
lease_start() { [ -n "$LEASE_PID" ] && return; ( while :; do echo 1 > $P/renew; sleep 5; done ) & LEASE_PID=$!; echo "lease keeper pid $LEASE_PID"; }
lease_stop() { [ -n "$LEASE_PID" ] && { kill $LEASE_PID; wait $LEASE_PID 2>/dev/null; }; LEASE_PID=; }

setp() { echo "$2" > $P/$1; local rc=$?; echo "set $1=$2 rc=$rc read=$(cget $1)"; return $rc; }

# iperf3 srv->client (-R): iperf <ns|-> <secs> <json>  -> prints Mbit/s
iperf() { local pre=""; [ "$1" = - ] || pre="ip netns exec $1"
  $pre iperf3 -c 10.0.0.1 -R -t $2 -J > $3 2>&1
  python3 -c "import json,sys;d=json.load(open(sys.argv[1]));print('%.1f'%(d['end']['sum_received']['bits_per_second']/1e6))" $3 2>/dev/null || echo 0; }

# slab_cmp <before> <after> <pct>: PASS if skbuff_head_cache and the kmalloc-* total are each within pct% (or +64 objects) of before
slab_cmp() {
  awk -v pct=$3 'NR==FNR{b[$1]=$2;next} {a[$1]=$2}
    END{ bs=b["skbuff_head_cache"]; as=a["skbuff_head_cache"]
         for(k in b) if(k ~ /^kmalloc-/){bk+=b[k]; ak+=a[k]}
         ok=1
         if (as > bs*(1+pct/100) && as-bs > 64) ok=0
         if (ak > bk*(1+pct/100) && ak-bk > 64) ok=0
         printf "skbuff_head_cache %d->%d kmalloc-total %d->%d (limit +%d%%) %s\n", bs, as, bk, ak, pct, ok?"WITHIN":"ABOVE"
         exit !ok }' "$1" "$2"
}
# settle and compare: retry up to 6 x 10 s, the last comparison is printed
slab_settle_cmp() { local i; for i in 1 2 3 4 5 6; do sync; echo 2 > /proc/sys/vm/drop_caches
  $G/slab_snapshot.sh > $2; slab_cmp $1 $2 $3 > $2.cmp && { cat $2.cmp; return 0; }; sleep 10; done; cat $2.cmp; return 1; }

topo_rmnet() { # (re)create the rmnet_data0 <-> veth-srv pair with the brief 5.4 settings
  ip link add rmnet_data0 type veth peer name veth-srv || return 1
  ip link set veth-srv netns srv
  ip addr add 10.0.0.2/24 dev rmnet_data0; ip link set rmnet_data0 up
  ip netns exec srv ip addr add 10.0.0.1/24 dev veth-srv
  ip netns exec srv ip link set veth-srv up
  ip netns exec srv ethtool -K veth-srv tso off gso off sg off tx off >/dev/null 2>&1
  ethtool -K rmnet_data0 rx off gro off >/dev/null 2>&1
}
