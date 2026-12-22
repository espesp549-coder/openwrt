# pingrun.sh <new binary> <offsets> <loads...> ; link by env RTT2(one-way ms) RATE UP_MBIT QUEUE_MS VARY ; loads like 1,0
B=$1; OFF=$2; shift 2; export JUMP_S JUMP_MS QUEUE_MS UP_MBIT VARY
NEW=$B bash up.sh ${RTT2:-25} ${LOSS:-0} ${RATE:-40}; ip netns exec xsrv sysctl -qw net.ipv4.tcp_congestion_control=${CC:-cubic} net.ipv4.tcp_wmem='4096 65536 8388608'; kill $(cat race.pid) $(sed -n 2p pids); sleep .2
ip netns exec xsrv python3 pingsrv.py >/dev/null 2>&1 & echo $! >> pids; sleep .8
for o in $OFF; do for l in "$@"; do for v in ${WHO:-old:20000 new:21000}; do echo "[$o] load $l ${v%:*}: $(timeout 40 python3 ping.py $((${v#*:}+o)) ${l%,*} ${l#*,} ${T:-6})"; sleep .7; done; done; done
[ -n "$FETCH" ] && for o in $OFF; do for v in ${WHO:-old:20000 new:21000}; do echo "[$o] load fetch ${v%:*}: $(timeout 60 python3 fetch.py $((${v#*:}+o)))"; done; done
bash down.sh; ip netns del xsrv
