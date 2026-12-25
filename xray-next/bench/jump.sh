# jump.sh <binary> <offset>: the link changes in the middle of a download (JUMP_S, JUMP_MS, RATE2 of link)
export JUMP_S JUMP_MS RATE2 QUEUE_MS UP_MBIT
NEW=$1 bash up.sh ${RTT2:-25} 0 ${RATE:-40}; ip netns exec xsrv sysctl -qw net.ipv4.tcp_congestion_control=cubic net.ipv4.tcp_wmem='4096 65536 8388608'; kill $(cat race.pid) $(sed -n 2p pids); sleep .2
ip netns exec xsrv python3 pingsrv.py >/dev/null 2>&1 & echo $! >> pids; sleep .8
timeout 40 python3 rate.py $((21000+$2)) ${SEC:-20}; bash down.sh; ip netns del xsrv
