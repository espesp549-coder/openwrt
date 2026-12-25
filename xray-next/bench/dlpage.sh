# dlpage.sh <new binary>: opening pages while a big download runs
export QUEUE_MS UP_MBIT; NEW=$1 bash up.sh 25 0 40; ip netns exec xsrv sysctl -qw net.ipv4.tcp_congestion_control=cubic; kill $(cat race.pid)
for o in 0 1; do for v in old:20000 new:21000; do p=127.0.0.1:$((${v#*:}+o))
 ./load.bin bulk $p 1 1000 200000000 >/dev/null 2>&1 & b=$!; sleep 3
 echo "[$o] ${v%:*}: $(timeout 40 ./load.bin page $p 6 300 2>&1 | tr '\n' ' ')"; kill $b; sleep 1; done; done
bash down.sh; ip netns del xsrv
