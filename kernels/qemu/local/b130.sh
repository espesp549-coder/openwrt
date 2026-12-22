# one download at 130 Mbit/s, small rmem_max: b130.sh <rounds>; median later
cd $S/xn/bench; sysctl -qw net.core.rmem_max=163840; W="XRAY_LOWPING"
one() { # name binary env vary
 export VARY=$4 QUEUE_MS=300 UP_MBIT=30
 ./link.bin xsrv 25 0 130 > link.log 2>&1 & echo $! > pids
 for i in $(seq 50); do ip -n xsrv addr show ts0 2>/dev/null | grep -q 10.99.0.2 && break; sleep .1; done; sleep .3
 ip netns exec xsrv sysctl -qw net.ipv4.tcp_congestion_control=cubic net.ipv4.tcp_wmem='4096 65536 8388608'
 ip netns exec xsrv ./load.bin serve 127.0.0.1:9000 > serve.log 2>&1 & echo $! >> pids
 ip netns exec xsrv $S/warm.amd run -c srv.json > srv.log 2>&1 & echo $! >> pids
 env $3 $2 run -c new.json > new.log 2>&1 & echo $! >> pids; sleep 2
 r=$(timeout 40 python3 rate.py 21001 24); echo "vary=$4 $1: $r | mean after 4 s $(echo $r | tr ' ' '\n' | tail -n +3 | awk '{s+=$1}END{printf "%.0f",s/NR}')"
 kill $(cat pids); sleep .5; ip netns del xsrv 2>/dev/null; sleep .3; }
for r in $(seq $1); do for v in ${VS:-0 1}; do
 one off $S/warm.amd XRAY_LOWPING=off $v; one old-default $S/warm.amd A=1 $v; one new-default $S/new.amd A=1 $v; one new-100ms $S/new.amd XRAY_LOWPING_MS=100 $v; done; done
sysctl -qw net.core.rmem_max=4194304; echo done
