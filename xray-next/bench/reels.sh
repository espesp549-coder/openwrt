# reels.sh <binary> <offset> <seconds> <kbit/s>: in namespaces of its own, so several can run side by side
[ -z "$IN" ] && { export IN=1; exec unshare -mn bash "$0" "$@"; }
cd "$(dirname "$0")"; mount -t tmpfs t /run/netns 2>/dev/null || { mkdir -p /run/netns; mount -t tmpfs t /run/netns; }; ip link set lo up
sysctl -qw net.ipv4.tcp_rmem="4096 524288 8388608" net.ipv4.tcp_wmem="4096 65536 8388608" net.ipv4.tcp_timestamps=0 net.ipv4.tcp_slow_start_after_idle=0
export DELACK SEG ACK_MS ACK_HI ACK_LO ACK_HIN ACK_LON PIECE PHASE GAP BG QUEUE_MS UP_MBIT VARY VLOW WANDER; L=$(mktemp -d); trap 'kill $(jobs -p) 2>/dev/null; wait 2>/dev/null; rm -r $L' EXIT
./link.bin xsrv ${RTT2:-35} ${LOSS:-0} ${RATE:-40} >> ${LLOG:-$L/link} 2>&1 &
for i in $(seq 50); do ip -n xsrv addr show ts0 2>/dev/null | grep -q 10.99.0.2 && break; sleep .1; done; sleep .3
ip netns exec xsrv sysctl -qw net.ipv4.tcp_wmem="4096 65536 8388608" net.ipv4.tcp_congestion_control=${CC:-cubic} 
ip netns exec xsrv python3 reelsrv.py >/dev/null 2>&1 &
ip netns exec xsrv ../stock.amd run -c ${SRVC:-srv.json} > $L/srv 2>&1 &
sleep 1; GOMAXPROCS=1 GOGC=400 $1 run -c new.json > $L/new 2>&1 &
sleep 2; timeout $(($3+25)) python3 reels.py $((21000+$2)) $3 $4 2>${ELOG:-/dev/null} | tail -${TAILN:-1}
grep -aE '^PACE' $L/new > ${LOG:-/dev/null}; grep -aE '^panic|^fatal' $L/new
