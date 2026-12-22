# rate130.sh <official core amd64> <core without the rcvbuf fix amd64> <core with it amd64> <rounds>
# One download over httpupgrade at 130 Mbit/s, RTT 50 ms, with net.core.rmem_max=163840 like the device: Mbit/s of every 2 s and the mean
# after 4 s. Needs root, python3 conf.py with c.pem and k.pem, link.bin. The old value of rmem_max is put back at the end.
cd "$(dirname "$0")"; OLD=$(sysctl -n net.core.rmem_max); trap 'sysctl -qw net.core.rmem_max=$OLD' EXIT; sysctl -qw net.core.rmem_max=163840
sysctl -qw net.ipv4.tcp_allowed_congestion_control="$(sysctl -n net.ipv4.tcp_available_congestion_control)"
one() { # name binary environment vary
 export VARY=$4 QUEUE_MS=300 UP_MBIT=30
 ./link.bin xsrv 25 0 130 > link.log 2>&1 & echo $! > pids
 for i in $(seq 50); do ip -n xsrv addr show ts0 2>/dev/null | grep -q 10.99.0.2 && break; sleep .1; done; sleep .3
 ip netns exec xsrv sysctl -qw net.ipv4.tcp_congestion_control=cubic net.ipv4.tcp_wmem='4096 65536 8388608'
 ip netns exec xsrv python3 pingsrv.py > serve.log 2>&1 & echo $! >> pids
 ip netns exec xsrv $STOCK run -c srv.json > srv.log 2>&1 & echo $! >> pids
 env $3 $2 run -c new.json > new.log 2>&1 & echo $! >> pids; sleep 2
 r=$(timeout 40 python3 rate.py 21001 24); echo "vary=$4 $1: $r | mean after 4 s $(echo $r | tr ' ' '\n' | tail -n +3 | awk '{s+=$1}END{printf "%.0f",s/NR}')"
 kill $(cat pids); sleep .5; ip netns del xsrv 2>/dev/null; sleep .3; }
STOCK=$(realpath $1); WARM=$(realpath $2); NEW=$(realpath $3)
for r in $(seq $4); do for v in ${VS:-0 1}; do
 one off $WARM XRAY_LOWPING=off $v; one without-fix $WARM A=1 $v; one with-fix $NEW A=1 $v; one with-fix-100ms $NEW XRAY_LOWPING_MS=100 $v; done; done
