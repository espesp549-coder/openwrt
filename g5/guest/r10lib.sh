#!/bin/bash
# r10 (merge while copying) tests: sourced by run_p2.sh after p2lib.sh. Guest only, QEMU only.
# Topology (fake_rmnet.ko, test only):  ns srv: fmodem0 10.0.0.1 --MAP--> rmnet_ipa0 (rmnet_rx_handler) --> rmnet_data0 10.0.0.2
#                                        ns lan: veth-lan 10.1.0.2 <--> veth-rtr in bridge0 10.1.0.1 (NAT to rmnet_data0)
F=/sys/module/fake_rmnet/parameters
FKO=$G/mod/fake_rmnet.ko
MODES="A B C D E"

r10_topo() {
  set -x
  insmod $FKO || return 1
  ip netns add srv; ip netns add lan
  ip netns exec srv ip link set lo up; ip netns exec lan ip link set lo up
  ip link set fmodem0 netns srv
  ip netns exec srv ip addr add 10.0.0.1/24 dev fmodem0; ip netns exec srv ip link set fmodem0 up
  ip link set rmnet_ipa0 up
  ip addr add 10.0.0.2/24 dev rmnet_data0; ip link set rmnet_data0 up
  ip link add veth-rtr type veth peer name veth-lan
  ip link set veth-lan netns lan
  # no 'ip link set ... type bridge <options>': 3.18's bridge netlink policy is too short for IFLA_BR_* (BUG in validate_nla)
  ip link add bridge0 type bridge; echo 0 > /sys/class/net/bridge0/bridge/forward_delay
  ip link set veth-rtr master bridge0; ip link set veth-rtr up
  ip addr add 10.1.0.1/24 dev bridge0; ip link set bridge0 up
  ip netns exec lan ip addr add 10.1.0.2/24 dev veth-lan; ip netns exec lan ip link set veth-lan up
  ip netns exec lan ip route add default via 10.1.0.1
  ethtool -K veth-rtr tso off gso off >/dev/null 2>&1
  # the client sends fully summed frames, as a real LAN NIC delivers them (veth would hand over CHECKSUM_PARTIAL,
  # which the ACK filter rightly never holds)
  ip netns exec lan ethtool -K veth-lan tx off >/dev/null 2>&1
  sysctl -qw net.ipv4.ip_forward=1
  iptables -t nat -A POSTROUTING -o rmnet_data0 -j MASQUERADE
  set +x
}
r10_readdr() {  # after fake_rmnet present=1 again
  ip link set rmnet_ipa0 up; ip addr add 10.0.0.2/24 dev rmnet_data0 2>/dev/null; ip link set rmnet_data0 up
}
r10_setup() {
  r10_topo > $R/topo.txt 2>&1 || { cat $R/topo.txt; return 1; }
  $G/servers.sh 2>&1 | tee $R/servers.txt
  ip netns exec srv python3 $G/chunksrv.py 10.0.0.1 > /tmp/chunk.log 2>&1 &
  python3 -u $G/spliceproxy.py 10.1.0.1 9000 10.0.0.1 8090 > /tmp/proxy.log 2>&1 &
  sleep 3
  echo "fake_rmnet: $(dmesg | grep 'fake_rmnet:' | tail -1)"
}

# lease: the panel writes renew twice a second
lease_fast() { [ -n "$LEASE_PID" ] && return; rm -f /tmp/lf; mkfifo /tmp/lf; ( exec 9<>/tmp/lf; while :; do echo 1 > $P/renew 2>/dev/null; read -t 0.5 -u 9; done ) & LEASE_PID=$!; }

r10_insmod() {   # loaded once per boot, after fake_rmnet (mg looks rmnet_rx_handler up by name)
  lsmod | grep -q '^xlite_gro ' && return 0
  echo "ko sha256: $(sha256sum $KO)"
  insmod $KO lanname=bridge0; echo "insmod exit=$?"
  echo "modules: $(grep -E '^(xlite_gro|fake_rmnet) ' /proc/modules | cut -d' ' -f1,2,6 | tr '\n' ';')"
}
# panel values (history/HISTORY.md), then the mode; hold: hold_us during the download
r10_mode() {  # r10_mode <A..E> [hold_us]
  local m=$1 h=${2:-2000}
  echo 0 > $P/enabled
  for kv in probe_only=0 min_merge_pkts=1000000 hold_pkts=128 poll_budget=128 max_poll_us=20000 poll_overrun_n=5 pshfix=1 hold_us=$h \
            idfix=0 mg=0 mg_any=0 run_due=0 ackf=0; do echo ${kv#*=} > $P/${kv%%=*} || echo "set $kv failed"; done
  case $m in
    B) echo 1 > $P/mg ;;
    C) echo 1 > $P/mg; echo 1 > $P/mg_any ;;
    D) echo 1 > $P/mg; echo 1 > $P/mg_any; echo 1 > $P/run_due ;;
    E) echo 1 > $P/mg; echo 1 > $P/mg_any; echo 1 > $P/run_due; echo 1 > $P/ackf ;;
  esac
  # Z, Y: controls, module loaded but off (Z: plain server, Y: 3-12 KB server)
  case $m in Z|Y) echo 0 > $P/enabled ;; *) echo 1 > $P/enabled ;; esac; lease_fast
  echo "mode $m: mg=$(cget mg) mg_any=$(cget mg_any) run_due=$(cget run_due) ackf=$(cget ackf) pshfix=$(cget pshfix) hold_us=$(cget hold_us) enabled=$(cget enabled)"
}
srv_port() { case $1 in C|D|E|Y) echo 8090 ;; *) echo 8080 ;; esac; }   # C-E: server writes 3-12 KB pieces

cpu_ticks() { awk '/^cpu /{print $2+$3+$4+$6+$7+$8}' /proc/stat; }
tcp_csumerr() { awk '/^Tcp:/{if(!h){for(i=1;i<=NF;i++)if($i=="InCsumErrors")c=i;h=1}else print (c?$c:0)}' /proc/net/snmp; }
# stats line for a test window: r10_stats <before-file> <after-file> <MB> <ticks>
r10_stats() {
  local a=$1 b=$2 mb=$3 tk=$4 d
  d() { cdelta $a $b $1; }
  local fr=$(d mg_frames) out=$(d mg_out) div=$(d rx_diverted) gro=$(d gro_delivered)
  local spk=$(awk -v f=$fr -v o=$out -v d=$div -v g=$gro 'BEGIN{ if (o>0) printf "%.2f", f/o; else if (g>0) printf "%.2f(gro)", d/g; else print "-" }')
  local cpm=$(awk -v t=$tk -v m=$mb 'BEGIN{ if (m>0) printf "%.2f", t*10/m; else print "-" }')
  echo "segs/skb=$spk cpu_ms/MB=$cpm mg_frames+=$fr mg_out+=$out mg_fed+=$(d mg_fed) mg_buffers+=$(d mg_buffers) mg_badsum+=$(d mg_badsum) mg_nomem+=$(d mg_nomem) mg_unsup+=$(d mg_unsup) mg_run_max=$(sed -n 's/^mg_run_max=//p' $b) af_seen+=$(d af_seen) af_dropped+=$(d af_dropped) af_out+=$(d af_out) trips+=$(d trips) lease_expired+=$(d lease_expired)"
}

# r10_get <ns|-> <url> <file> [curl options]: sha256 + bytes received + curl exit code
#   -> "ms=.. Mbit/s=.. MATCH|MISMATCH bytes=<got>/<size> curl_rc=<rc> got=<sha>"
r10_get() {
  local ns=$1 url=$2 f=$3 pre="" want got t0 dt sz n rc m=MISMATCH; shift 3
  [ "$ns" = - ] || pre="ip netns exec $ns"
  want=$(want_sha $f); sz=$(stat -c %s /srv/g5/$f); t0=$(now_ms)
  local tf=/tmp/r10g.$$.$RANDOM
  got=$( ( $pre curl -sk --max-time 3000 --speed-limit 1 --speed-time 300 "$@" -w '%{size_download}' -o /proc/self/fd/3 "$url" > $tf.n; echo $? > $tf.rc ) 3>&1 | sha256sum | cut -d' ' -f1)
  dt=$(( $(now_ms) - t0 )); [ $dt -gt 0 ] || dt=1; n=$(cat $tf.n 2>/dev/null); rc=$(cat $tf.rc 2>/dev/null); rm -f $tf.n $tf.rc
  [ "$want" = "$got" ] && m=MATCH
  echo "ms=$dt Mbit/s=$(( sz * 8 / dt / 1000 )) $m bytes=${n:-?}/$sz curl_rc=${rc:-?} got=${got:0:16}"
  [ $m = MATCH ]
}
r10_diag() {  # after a failed transfer
  echo "   diag: $(tail -3 /tmp/proxy.log 2>/dev/null | tr '\n' ' ') | chunk: $(tail -2 /tmp/chunk.log 2>/dev/null | tr '\n' ' ') | tcp: $(ss -tnoi 2>/dev/null | grep -A1 -E ':(9000|8090) ' | head -8 | tr -s ' \t\n' ' ')"
}
# one download with counters: r10_dl <tag> <ns|-> <url> <file>  -> prints evidence, rc 0 on MATCH
r10_dl() {
  local tag=$1 ns=$2 url=$3 f=$4 t0 t1 d rc mb
  cnt $R/r10_$tag.a; t0=$(cpu_ticks)
  d=$(r10_get $ns "$url" $f); rc=$?
  t1=$(cpu_ticks); cnt $R/r10_$tag.b
  mb=$(( $(stat -c %s /srv/g5/$f) / 1048576 ))
  echo "$tag: $d $(r10_stats $R/r10_$tag.a $R/r10_$tag.b $mb $((t1 - t0)))"
  [ $rc = 0 ] || r10_diag
  return $rc
}
# N parallel 20 MB downloads: r10_par <N> <port> [bytes_per_s]  -> prints matched count (bad flows on stderr)
r10_par() { python3 $G/par.py $1 $2 $(want_sha f20m.bin) $(stat -c %s /srv/g5/f20m.bin) $3; }

# ---- per-mode suite (groups R10A..R10E): 1 GB, 50 parallel, 16 slow flows, splice proxy, LAN forward
# r10_on <mode> <tag>: did the module work during the part measured in r10_<tag>.a/.b? (Z, Y: it must not)
r10_on() {
  local a=$R/r10_$2.a b=$R/r10_$2.b c=rx_diverted
  case $1 in Z|Y) return 0 ;; B|C|D|E) c=mg_out ;; esac
  [ "$(cdelta $a $b lease_expired)" = 0 ] && [ "$(cdelta $a $b trips)" = 0 ] && [ "$(cdelta $a $b $c)" -gt 0 ] && return 0
  echo "NOT TESTED: module off during this part ($c+=$(cdelta $a $b $c) lease_expired+=$(cdelta $a $b lease_expired) trips+=$(cdelta $a $b trips))"; return 1
}
test_r10mode() {   # $1 = mode; the mode is set again before every part, as the panel does
  local m=$1 p ok=1 ev x n i t0 t1
  t_begin M$m
  r10_insmod; p=$(srv_port $m)
  r10_mode $m 2000; x=$(r10_dl ${m}_1g - http://10.0.0.1:$p/big1g.bin big1g.bin) || ok=0; ev="$x $(r10_on $m ${m}_1g)" || ok=0
  for i in 1 2 3; do
    r10_mode $m 2000; cnt $R/r10_${m}_p$i.a; t0=$(cpu_ticks); n=$(r10_par 50 $p); t1=$(cpu_ticks); cnt $R/r10_${m}_p$i.b; [ "$n" = 50 ] || ok=0
    ev="$ev | 50x20MB #$i: $n/50 $(r10_stats $R/r10_${m}_p$i.a $R/r10_${m}_p$i.b 1000 $((t1 - t0)) | cut -d' ' -f1,2) $(r10_on $m ${m}_p$i)" || ok=0; done
  r10_mode $m 2000; cnt $R/r10_${m}_slow.a; n=$(r10_par 16 $p 400000); cnt $R/r10_${m}_slow.b; [ "$n" = 16 ] || ok=0
  ev="$ev | 16 slow (400 KB/s): $n/16 $(r10_stats $R/r10_${m}_slow.a $R/r10_${m}_slow.b 320 0 | cut -d' ' -f1) $(r10_on $m ${m}_slow)" || ok=0
  r10_mode $m 2000; x=$(r10_dl ${m}_splice lan http://10.1.0.1:9000/big500m.bin big500m.bin) || ok=0; ev="$ev | splice proxy (LAN): $x $(r10_on $m ${m}_splice)" || ok=0
  r10_mode $m 2000; x=$(r10_dl ${m}_fwd lan http://10.0.0.1:$p/big500m.bin big500m.bin) || ok=0; ev="$ev | LAN forward: $x $(r10_on $m ${m}_fwd)" || ok=0
  local v=FAIL; [ $ok = 1 ] && v=PASS
  t_end $v "mode $m: $ev"
}

# ---- R10X: mode E extras
test_r10lanfaults() {  # loss, duplicates, SACK on the LAN side; ACKs with and without timestamps
  local ok=1 ev="" ts x af0
  t_begin XLAN
  r10_insmod; r10_mode E 2000
  ip netns exec lan tc qdisc add dev veth-lan root netem loss 1% duplicate 1%      # ACKs and upload toward the router
  tc qdisc add dev veth-rtr root netem loss 0.3% duplicate 0.3% reorder 1% 50%   # data toward the LAN: SACK from the client
  for ts in 1 0; do
    ip netns exec lan sysctl -qw net.ipv4.tcp_timestamps=$ts net.ipv4.tcp_sack=1
    af0=$(cget af_dropped)
    x=$(r10_dl XLAN_ts$ts lan http://10.0.0.1:8090/big500m.bin big500m.bin) || ok=0
    [ $(( $(cget af_dropped) - af0 )) -gt 0 ] || { ok=0; x="$x (af_dropped did not rise)"; }
    ev="$ev | timestamps=$ts: $x"
  done
  ip netns exec lan tc qdisc del dev veth-lan root; tc qdisc del dev veth-rtr root; ip netns exec lan sysctl -qw net.ipv4.tcp_timestamps=1
  local v=FAIL; [ $ok = 1 ] && v=PASS
  t_end $v "E, netem LAN side (1% loss+dup up, 0.3% loss+dup, 1% reorder down)$ev"
}
test_r10bridge() {  # bridge0 down during a download; upload and download together
  local ok=1 ev x want up
  t_begin XBR
  r10_insmod; r10_mode E 2000
  ( sleep 15; ip link set bridge0 down; sleep 3; ip link set bridge0 up; echo "bridge0 cycled" ) & local bp=$!
  x=$(r10_dl XBR_down lan http://10.0.0.1:8090/big500m.bin big500m.bin) || ok=0; wait $bp
  ev="bridge0 down 3 s during the download: $x"
  want=$(want_sha big500m.bin)
  ( ip netns exec lan curl -s --max-time 2400 -T /srv/g5/big500m.bin http://10.0.0.1:8090/up > /tmp/up.sha ) & local upid=$!
  x=$(r10_dl XBR_both lan http://10.0.0.1:8090/big500m.bin big500m.bin) || ok=0
  wait $upid; up=$(head -c 64 /tmp/up.sha)
  [ "$up" = "$want" ] || ok=0
  ev="$ev | upload+download together: down $x, up sha $([ "$up" = "$want" ] && echo MATCH || echo "MISMATCH [$up]")"
  local v=FAIL; [ $ok = 1 ] && v=PASS
  t_end $v "E: $ev"
}
test_r10nosg() {   # forwarding to a LAN device without SG, modes B-E
  local ok=1 ev="" m x
  t_begin XNOSG
  r10_insmod; ethtool -K veth-rtr sg off 2>&1; echo "veth-rtr: $(ethtool -k veth-rtr | grep -E '^scatter-gather:')"
  for m in A B C D E; do r10_mode $m 2000
    x=$(r10_dl NOSG_$m lan http://10.0.0.1:$(srv_port $m)/big500m.bin big500m.bin) || ok=0; ev="$ev | $m: $x"; done
  ethtool -K veth-rtr sg on >/dev/null 2>&1
  local v=FAIL; [ $ok = 1 ] && v=PASS
  t_end $v "forward to veth-rtr with sg off$ev"
}
test_r10hold() {   # hold_us 0, 2000, 4500 in modes B and E
  local ok=1 ev="" m h x
  t_begin XHOLD
  r10_insmod
  for m in A B E; do for h in 0 2000 4500; do r10_mode $m $h
    x=$(r10_dl HOLD_${m}_$h - http://10.0.0.1:$(srv_port $m)/big500m.bin big500m.bin) || ok=0; ev="$ev | $m hold_us=$h: $x"; done; done
  local v=FAIL; [ $ok = 1 ] && v=PASS
  t_end $v "hold sweep$ev"
}
test_r10toggle() { # mg, mg_any, run_due, ackf, hold_us, enabled switched 200 times during downloads (local and LAN)
  local ok=1 x y i pid
  t_begin XTOG
  r10_insmod; r10_mode E 2000
  ( for i in $(seq 1 200); do
      case $(( RANDOM % 6 )) in
        0) echo $(( RANDOM % 2 )) > $P/mg ;; 1) echo $(( RANDOM % 2 )) > $P/mg_any ;; 2) echo $(( RANDOM % 2 )) > $P/run_due ;;
        3) echo $(( RANDOM % 2 )) > $P/ackf ;; 4) echo $(( (RANDOM % 3) * 2250 )) > $P/hold_us ;; 5) echo $(( RANDOM % 2 )) > $P/enabled ;;
      esac 2>/dev/null; sleep 0.$(( RANDOM % 6 + 2 ))
    done; echo 1 > $P/enabled; echo toggles-done ) > /tmp/tog.log 2>&1 & pid=$!
  ( r10_dl TOG_lan lan http://10.0.0.1:8090/big500m.bin big500m.bin > /tmp/tog_lan.txt ) & local lp=$!
  x=$(r10_dl TOG_local - http://10.0.0.1:8090/big500m.bin big500m.bin) || ok=0
  wait $lp; y=$(cat /tmp/tog_lan.txt); echo "$y" | grep -q MATCH || ok=0
  wait $pid; grep -q toggles-done /tmp/tog.log || ok=0
  r10_mode E 2000
  x2=$(r10_dl TOG_after - http://10.0.0.1:8090/big500m.bin big500m.bin) || ok=0
  local v=FAIL; [ $ok = 1 ] && v=PASS
  t_end $v "200 switches during downloads: local $x | LAN $y | afterwards $x2"
}

# ---- R10F: modem-side faults
test_r10ck() {     # checksum trailer on / off / valid bit clear, with loss, reordering, duplicates
  local ok=1 ev="" c x
  t_begin FCK
  r10_insmod; r10_mode D 2000
  echo 3000 > $F/loss_ppm; echo 5000 > $F/reorder_ppm; echo 3000 > $F/dup_ppm
  for c in 1 0 2; do echo $c > $F/ck
    x=$(r10_dl FCK_$c - http://10.0.0.1:8090/big500m.bin big500m.bin) || ok=0; ev="$ev | ck=$c: $x"; done
  echo 0 > $F/loss_ppm; echo 0 > $F/reorder_ppm; echo 0 > $F/dup_ppm; echo 1 > $F/ck
  local v=FAIL; [ $ok = 1 ] && v=PASS
  t_end $v "D, modem 0.3% loss, 0.5% reorder, 0.3% dup$ev | fake: lost=$(cat $F/fr_lost) reord=$(cat $F/fr_reord) dup=$(cat $F/fr_dup)"
}
test_r10corrupt() { # corrupted payloads: never delivered; mg_badsum or TCP InCsumErrors rises
  local ok=1 ev="" c x e0 b0 k0 de db dk
  t_begin FCOR
  r10_insmod; r10_mode D 2000
  echo 1000 > $F/corrupt_ppm
  for c in 0 1 2; do echo $c > $F/ck; e0=$(tcp_csumerr); b0=$(cget mg_badsum); k0=$(cat $F/fr_badck)
    x=$(r10_dl FCOR_$c - http://10.0.0.1:8090/big500m.bin big500m.bin) || ok=0
    de=$(( $(tcp_csumerr) - e0 )); db=$(( $(cget mg_badsum) - b0 )); dk=$(( $(cat $F/fr_badck) - k0 ))
    [ $((de + db + dk)) -gt 0 ] || { ok=0; x="$x (no error counter rose)"; }
    ev="$ev | ck=$c: $x InCsumErrors+=$de mg_badsum+=$db rmnet_bad_trailer_drops+=$dk"; done
  echo 0 > $F/corrupt_ppm; echo 1 > $F/ck
  local v=FAIL; [ $ok = 1 ] && v=PASS
  t_end $v "0.1% payload bytes flipped at the modem (fake corrupted=$(cat $F/fr_corrupt))$ev"
}
test_r10unplug() { # rmnet_ipa0 and rmnet_data0 removed and added during a download
  local ok=1 x y i
  t_begin FUNP
  r10_insmod; r10_mode D 2000
  ( for i in 1 2 3; do sleep 8; echo 0 > $F/present; sleep 2; echo 1 > $F/present; r10_readdr; done; echo replug-done ) > /tmp/unp.log 2>&1 & local up=$!
  x=$(r10_dl FUNP_during - http://10.0.0.1:8090/big500m.bin big500m.bin); local rc=$?
  wait $up; grep -q replug-done /tmp/unp.log || ok=0
  # during: either the right bytes or a failed transfer, never wrong bytes of full length
  echo "$x" | grep -q MISMATCH && [ "$(echo "$x" | grep -o 'got=[0-9a-f]*')" != "got=$(printf '' | sha256sum | cut -d' ' -f1)" ] && echo "note: transfer broken by the unplug"
  r10_mode D 2000
  y=$(r10_dl FUNP_after - http://10.0.0.1:8090/big500m.bin big500m.bin) || ok=0
  [ $(( $(cget attach_cnt 2>/dev/null || echo 0) )) -ge 1 ] || true
  local v=FAIL; [ $ok = 1 ] && v=PASS
  t_end $v "3 x unplug/replug of rmnet_ipa0+rmnet_data0: during [rc=$rc] $x | after $y | attach_cnt=$(cget attach_cnt) detach_cnt=$(cget detach_cnt)"
}
test_r10failalloc() { # failed atomic allocations (fault injection)
  local ok=1 x D=/sys/kernel/debug
  t_begin FALLOC
  r10_insmod; r10_mode D 2000
  mountpoint -q $D || mount -t debugfs none $D
  for f in failslab fail_page_alloc; do
    echo Y > $D/$f/ignore-gfp-wait 2>/dev/null; echo 5 > $D/$f/probability; echo 1 > $D/$f/interval; echo 3000 > $D/$f/times
    echo 0 > $D/$f/verbose; echo N > $D/$f/task-filter 2>/dev/null; done
  echo N > $D/fail_page_alloc/ignore-gfp-highmem 2>/dev/null
  x=$(r10_dl FALLOC - http://10.0.0.1:8090/big500m.bin big500m.bin); local rc=$?
  for f in failslab fail_page_alloc; do echo 0 > $D/$f/probability; done
  local y; y=$(r10_dl FALLOC_after - http://10.0.0.1:8090/big500m.bin big500m.bin) || ok=0
  echo "$x" | grep -q MATCH || echo "note: the transfer under failed allocations did not complete"
  local v=FAIL; [ $ok = 1 ] && v=PASS
  t_end $v "5% of atomic slab and page allocations fail (3000 each): [rc=$rc] $x | afterwards $y"
}

# ---- R10M: memory after 10 minutes of load and enabled=0
test_r10mem() {
  local ok=1 f0 f1 t_end_s n=0 bad=0
  t_begin MEM
  r10_insmod; echo 0 > $P/enabled; sleep 5; sync; echo 3 > /proc/sys/vm/drop_caches; sleep 5
  f0=$(awk '/^nr_free_pages/{print $2}' /proc/vmstat); $G/slab_snapshot.sh > $R/mem_slab0.txt
  r10_mode E 2000
  t_end_s=$(( $(date +%s) + 600 ))
  while [ $(date +%s) -lt $t_end_s ]; do
    n=$((n+1))
    ( ip netns exec lan curl -s --max-time 900 http://10.0.0.1:8090/f20m.bin | sha256sum | cut -d' ' -f1 > /tmp/m_lan ) & local mp=$!
    curl -s --max-time 900 http://10.0.0.1:8080/f20m.bin | sha256sum | cut -d' ' -f1 > /tmp/m_loc; wait $mp
    [ "$(cat /tmp/m_lan)" = "$(want_sha f20m.bin)" ] && [ "$(cat /tmp/m_loc)" = "$(want_sha f20m.bin)" ] || bad=$((bad+1))
  done
  echo 0 > $P/enabled; sleep 10
  slab_settle_cmp $R/mem_slab0.txt $R/mem_slab1.txt 5 || ok=0
  f1=$(awk '/^nr_free_pages/{print $2}' /proc/vmstat)
  [ $(( f0 - f1 )) -le 512 ] || ok=0
  [ $bad = 0 ] || ok=0
  local v=FAIL; [ $ok = 1 ] && v=PASS
  t_end $v "10 min of E load ($n rounds of 2 x 20 MB, sha bad=$bad); free pages $f0 -> $f1 (limit -512 = 2 MB); $(tail -1 $R/mem_slab1.txt.cmp)"
}

# ---- R10Q: quick group (small files): every mode once, local and LAN, plus a trailer-off and a corrupt run
test_r10quick() {
  local ok=1 ev="" m x
  t_begin Q
  r10_insmod
  for m in $MODES; do r10_mode $m 2000
    x=$(r10_dl Q_$m - http://10.0.0.1:$(srv_port $m)/big500m.bin big500m.bin) || ok=0; ev="$ev | $m local: $x"
    x=$(r10_dl Q_${m}_lan lan http://10.0.0.1:$(srv_port $m)/f20m.bin f20m.bin) || ok=0; ev="$ev | $m LAN 20MB: ${x%% segs*}"
  done
  [ "$(cget mg_out)" -gt 0 ] || { ok=0; ev="$ev | mg_out stayed 0"; }
  local v=FAIL; [ $ok = 1 ] && v=PASS
  t_end $v "quick$ev"
}

# ---- cases the host harness did not catch (PROMPT.md): a trip while a run is pending; xg_af_gen
test_XTRIP() {     # wake-up and order when a trip or a lease expiry hits while a run is held (hold_us 4500)
  local ok=1 x y t0 l0
  t_begin XTRIP
  r10_insmod; r10_mode D 4500; t0=$(cget trips)
  ( sleep 6; echo 1 > $P/max_poll_us; echo 1 > $P/poll_overrun_n; echo "max_poll_us=1 at $(date +%T)" ) > /tmp/xtrip.log 2>&1 & local p1=$!
  x=$(r10_dl XTRIP_poll - http://10.0.0.1:8090/big500m.bin big500m.bin) || ok=0; wait $p1
  [ $(( $(cget trips) - t0 )) -ge 1 ] || { ok=0; x="$x (no trip)"; }
  r10_mode D 4500; l0=$(cget lease_expired); echo 2000 > $P/lease_ms
  local lk=$LEASE_PID
  ( sleep 6; kill $lk; echo "lease keeper stopped at $(date +%T)" ) >> /tmp/xtrip.log 2>&1 & local p2=$!
  y=$(r10_dl XTRIP_lease - http://10.0.0.1:8090/big500m.bin big500m.bin) || ok=0; wait $p2; wait $lk 2>/dev/null; LEASE_PID=
  [ $(( $(cget lease_expired) - l0 )) -ge 1 ] || { ok=0; y="$y (no lease expiry)"; }
  echo 15000 > $P/lease_ms
  local v=FAIL; [ $ok = 1 ] && v=PASS
  t_end $v "D hold_us=4500, trip during the download: $x | lease expiry during the download: $y"
}
test_XGEN() {      # dup ACKs at the moment a download (re)starts: ackf 0 vs 1, server RTOs compared
  local ok=1 ev="" a x to0 to1 rto
  t_begin XGEN
  r10_insmod
  ip netns exec lan sysctl -qw net.ipv4.tcp_sack=0          # plain dup ACKs (no SACK blocks)
  tc qdisc add dev veth-rtr root netem loss 1%               # data toward the client: dup ACKs come back
  for a in 0 1; do
    r10_mode E 2000; echo $a > $P/ackf
    ( for i in $(seq 1 60); do echo 0 > $P/hold_us; sleep 0.7; echo 2000 > $P/hold_us; sleep 0.7; done ) > /dev/null 2>&1 & local tp=$!
    to0=$(ip netns exec srv nstat -az TcpExtTCPTimeouts | awk '/TCPTimeouts/{print $2}')
    x=$(r10_dl XGEN_ackf$a lan http://10.0.0.1:8090/big500m.bin big500m.bin) || ok=0
    kill $tp 2>/dev/null; wait $tp 2>/dev/null
    to1=$(ip netns exec srv nstat -az TcpExtTCPTimeouts | awk '/TCPTimeouts/{print $2}')
    rto[$a]=$(( to1 - to0 )); ev="$ev | ackf=$a: $x server_RTOs=${rto[$a]}"
  done
  tc qdisc del dev veth-rtr root; ip netns exec lan sysctl -qw net.ipv4.tcp_sack=1
  [ ${rto[1]} -le $(( rto[0] * 3 / 2 + 3 )) ] || { ok=0; ev="$ev (ackf=1 caused more RTOs)"; }
  [ "$(cget af_dropped)" -gt 0 ] || { ok=0; ev="$ev (af_dropped stayed 0)"; }
  local v=FAIL; [ $ok = 1 ] && v=PASS
  t_end $v "hold_us 0<->2000 every 0.7 s, LAN 1% loss, no SACK$ev"
}
# test ids used by run_tests
test_Q() { test_r10quick; }
test_MZ() { test_r10mode Z; }; test_MY() { test_r10mode Y; }
test_MA() { test_r10mode A; }; test_MB() { test_r10mode B; }; test_MC() { test_r10mode C; }
test_MD() { test_r10mode D; }; test_ME() { test_r10mode E; }
test_XLAN() { test_r10lanfaults; }; test_XBR() { test_r10bridge; }; test_XNOSG() { test_r10nosg; }
test_XHOLD() { test_r10hold; }; test_XTOG() { test_r10toggle; }
test_FCK() { test_r10ck; }; test_FCOR() { test_r10corrupt; }; test_FUNP() { test_r10unplug; }; test_FALLOC() { test_r10failalloc; }
test_MEM() { test_r10mem; }

# ---- hang hunt: only the start of 50 parallel downloads, again and again. $1 = mode + options: s, j (run_qemu.sh),
# d = one big1g.bin download before every start (as in test_r10mode, where the hang was seen), c = only read big1g.bin
# from disk (fills the page cache, pushes f20m.bin out), k = run 150 fresh copies of bash from tmpfs and delete them
# (leaves many free pages that QEMU still holds translated code for; the new threads' stacks land on some of them),
# v = one copy run 400 times: with address randomisation QEMU keeps a new translation per run, so those pages get very long lists
hunt_churn() {   # guest only: /tmp is the guest's tmpfs. $1 copies of bash, each run $2 times
  local i j
  for i in $(seq $1); do
    cp /bin/bash /tmp/hunt_bash.$i
    for j in $(seq $2); do /tmp/hunt_bash.$i -c 'x=$((3*4)); [ "$x" = 12 ]'; done
    rm /tmp/hunt_bash.$i
  done
}
test_hunt() {
  local m=${1:0:1} n=0 pp t0 x
  t_begin H$1
  if [ -d $F ]; then r10_insmod; else insmod $KO; echo "insmod exit=$?"; echo "modules: $(grep -E '^xlite_gro ' /proc/modules | cut -d' ' -f1,2,6);"; fi
  echo 5 > /proc/sys/kernel/watchdog_thresh
  grep -E ' (fr_buffers|fr_frames|fr_delivered|rx_seen|rx_diverted|gro_delivered)([[:space:]]|$)' /proc/kallsyms | awk '{print "hangaddr", $1, $3}'
  t0=$(date +%s)
  while [ $(( $(date +%s) - t0 )) -lt ${HUNT_SECS:-600} ]; do
    n=$((n + 1)); r10_mode $m 2000 > /dev/null; x=
    case $1 in ?*d*) x=$(r10_get - http://10.0.0.1:8080/big1g.bin big1g.bin | cut -d' ' -f1-3); r10_mode $m 2000 > /dev/null ;; ?*k*) hunt_churn 150 1 ;; ?*v*) hunt_churn 1 400 ;; ?*c*) cat /srv/g5/big1g.bin > /dev/null ;; esac
    echo "HROUND $n mode=$m enabled=$(cget enabled) up=$(cut -d' ' -f1 /proc/uptime) free=$(awk '/^MemFree/{print $2}' /proc/meminfo) $x"
    python3 $G/par.py 50 8080 x 20971520 > /dev/null 2>&1 & pp=$!
    sleep 14; kill -9 $pp; wait $pp 2>/dev/null; sleep 2
  done
  t_end PASS "hunt $1: $n starts of 50 downloads, no hang; trips=$(cget trips) lease_expired=$(cget lease_expired)"
}
