#!/bin/sh
# G5 phase 1 (environment validation). Loads only hello.ko. Never xlite_gro.ko.
G=/opt/g5; R=$G/results; mkdir -p $R
S=$R/summary.txt; : > $S
res() { echo "$1" | tee -a $S; }
t() { date +%s; }
T0=$(t)
echo "=== G5 BEGIN ==="
{
echo "## uname -a"; uname -a
echo "## uname -r"; uname -r
echo "## uname -v"; uname -v
echo "## /proc/cmdline"; cat /proc/cmdline
echo "## nproc"; nproc; grep -c ^processor /proc/cpuinfo
} 2>&1 | tee $R/uname.txt
uname -a > $R/uname_a.txt
uname -v > $R/uts_version_guest.txt; echo "G5UTS: $(uname -v)"
if [ -r /proc/config.gz ]; then zcat /proc/config.gz > $R/proc_config.txt; else echo "IKCONFIG_PROC off: use uploaded .config" > $R/proc_config.txt; fi

$G/dmesg_check.sh start phase1
$G/slab_snapshot.sh > $R/slab_before.txt
$G/cpu_snapshot.sh > $R/cpu_before.txt

echo "## params.sh on missing dir"
$G/params.sh; rc=$?; echo "params.sh exit=$rc" | tee $R/params_missing.txt
[ $rc = 0 ] && res "P1 params.sh missing dir: PASS (exit 0)" || res "P1 params.sh missing dir: FAIL (exit $rc)"

echo "## hello module"
{
  ts=$(t)
  echo "sha256: $(sha256sum $G/mod/hello.ko)"
  echo "vermagic=$(modinfo -F vermagic $G/mod/hello.ko)"
  modinfo $G/mod/hello.ko
  echo "+ insmod"; insmod $G/mod/hello.ko; echo "insmod exit=$?"
  lsmod | grep hello
  echo "+ rmmod"; rmmod hello; echo "rmmod exit=$?"
  lsmod | grep -c '^hello' || true
  dmesg | grep 'g5 hello'
  echo "hello stage: $(( $(t) - ts ))s"
} 2>&1 | tee $R/hello.txt
grep -q 'insmod exit=0' $R/hello.txt && grep -q 'rmmod exit=0' $R/hello.txt && \
  grep -q 'g5 hello: loaded' $R/hello.txt && grep -q 'g5 hello: unloaded' $R/hello.txt \
  && res "P1 hello insmod/rmmod: PASS" || res "P1 hello insmod/rmmod: FAIL"

echo "## topology"
ts=$(t)
$G/topo.sh > $R/topo.txt 2>&1
{ ip -d link; ip addr; ip netns exec srv ip addr; ip netns exec lan ip addr; ip netns exec lan ip route
  echo "--- ethtool -k veth-srv"; ip netns exec srv ethtool -k veth-srv
  echo "--- ethtool -k rmnet_data0"; ethtool -k rmnet_data0
  echo "--- ethtool -k veth-rtr"; ethtool -k veth-rtr
  iptables -V; iptables -t nat -S; iptables -t mangle -S; sysctl net.ipv4.ip_forward
} >> $R/topo.txt 2>&1
cat $R/topo.txt
ip netns exec srv ethtool -k veth-srv > $R/ethtool_veth_srv.txt 2>&1
if grep -q '^tx-checksumming: off' $R/ethtool_veth_srv.txt && grep -q '^tcp-segmentation-offload: off' $R/ethtool_veth_srv.txt; then
  res "P1 veth-srv tx-checksumming off + TSO off: PASS"
else res "P1 veth-srv tx-checksumming off + TSO off: FAIL"; grep -E '^(tx-checksumming|tcp-segmentation-offload):' $R/ethtool_veth_srv.txt; fi
$G/servers.sh 2>&1 | tee $R/servers.txt
echo "topology stage: $(( $(t) - ts ))s" | tee -a $R/times.txt

dl() { # dl <label> <netns|-> <url> <file>
  lab=$1; ns=$2; url=$3; f=$4
  want=$(grep " $f\$" /srv/g5/SHA256SUMS | cut -d' ' -f1)
  ts=$(date +%s)
  if [ "$ns" = - ]; then got=$(curl -sk "$url" | sha256sum | cut -d' ' -f1)
  else got=$(ip netns exec $ns curl -sk "$url" | sha256sum | cut -d' ' -f1); fi
  dt=$(( $(date +%s) - ts )); [ $dt -gt 0 ] || dt=1
  sz=$(stat -c %s /srv/g5/$f)
  echo "$lab file=$f want=$want got=$got secs=$dt Mbit/s=$(( sz * 8 / dt / 1000000 ))" | tee -a $R/downloads.txt
  [ "$want" = "$got" ] && res "P1 download $lab: PASS (sha256 $got)" || res "P1 download $lab: FAIL (want $want got $got)"
}
echo "## downloads"
dl root-http-1g   - http://10.0.0.1:8080/big1g.bin big1g.bin
dl root-https-500m - https://10.0.0.1:8443/big500m.bin big500m.bin
dl root-http-20m  - http://10.0.0.1:8080/f20m.bin f20m.bin
dl lan-http-20m   lan http://10.0.0.1:8080/f20m.bin f20m.bin
dl lan-http-1g    lan http://10.0.0.1:8080/big1g.bin big1g.bin

echo "## TTL 65 in ns lan"
ip netns exec lan tcpdump -n -v -i veth-lan -c 20 'tcp and src host 10.0.0.1 and src port 8080' > $R/ttl_tcpdump.txt 2>&1 &
TP=$!; sleep 3
ip netns exec lan curl -s -o /dev/null http://10.0.0.1:8080/f20m.bin
sleep 1; kill $TP 2>/dev/null; wait $TP 2>/dev/null
cat $R/ttl_tcpdump.txt
n65=$(grep -c 'ttl 65' $R/ttl_tcpdump.txt); nall=$(grep -c ' ttl ' $R/ttl_tcpdump.txt)
[ "$n65" -gt 0 ] && [ "$n65" = "$nall" ] && res "P1 TTL 65 in lan: PASS ($n65/$nall packets ttl 65)" || res "P1 TTL 65 in lan: FAIL ($n65/$nall)"

echo "## iperf3"
ts=$(t)
for who in root lan; do
  if [ $who = root ]; then P=""; else P="ip netns exec lan"; fi
  $P iperf3 -c 10.0.0.1 -R -t 20 -J > $R/iperf3_$who.json 2>&1
  rate=$(python3 -c "import json,sys;d=json.load(open(sys.argv[1]));print('%.1f'%(d['end']['sum_received']['bits_per_second']/1e6))" $R/iperf3_$who.json 2>/dev/null)
  [ -n "$rate" ] && res "P1 iperf3 $who (srv->$who, 20 s): PASS ${rate} Mbit/s" || res "P1 iperf3 $who: FAIL (see iperf3_$who.json)"
done
echo "iperf3 stage: $(( $(t) - ts ))s" | tee -a $R/times.txt

echo "## device-likeness of received skbs (counters only; ip_summed cannot be read from user space)"
{ ethtool -S rmnet_data0 2>&1; ip -s link show rmnet_data0; ip netns exec srv ip -s link show veth-srv; } > $R/rx_stats.txt
cat $R/rx_stats.txt

$G/slab_snapshot.sh > $R/slab_after.txt
$G/cpu_snapshot.sh > $R/cpu_after.txt
$G/cpu_snapshot.sh diff $R/cpu_before.txt $R/cpu_after.txt | tee $R/cpu_delta.txt
echo "## helper demo: slab before/after"; paste $R/slab_before.txt $R/slab_after.txt
$G/dmesg_check.sh check phase1 > $R/dmesg_check.txt; cat $R/dmesg_check.txt
grep -q 'PASS' $R/dmesg_check.txt && res "P1 dmesg scan: PASS" || res "P1 dmesg scan: FAIL"
dmesg > $R/dmesg.txt
echo "guest total: $(( $(t) - T0 ))s" | tee -a $R/times.txt

echo "## SUMMARY"; cat $S
grep -q FAIL $S && echo "PHASE1: FAIL" || echo "PHASE1: PASS"
echo "=== G5 END ==="
sync
