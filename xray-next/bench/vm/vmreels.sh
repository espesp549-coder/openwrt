# vmreels.sh <port> <sec> <kbit/s> [held]: reels through a virtual machine of its own; "held": ACKs held back
[ -z "$IN" ] && { export IN=1; exec unshare -mn bash "$0" "$@"; }
cd "$(dirname "$0")"; mkdir -p /run/netns; mount -t tmpfs t /run/netns; ip link set lo up; L=$(mktemp -d); trap 'kill $(jobs -p) 2>/dev/null; wait 2>/dev/null; rm -r $L' EXIT
sysctl -qw net.ipv4.ip_forward=1; ip tuntap add tapv mode tap; ip addr add 172.31.0.1/24 dev tapv; ip link set tapv up
export QUEUE_MS UP_MBIT VARY VLOW WANDER GAP PHASE; cd ../bench; ./link.bin xsrv ${RTT2:-35} ${LOSS:-0} ${RATE:-40} >/dev/null 2>&1 &
sleep 1.5; cd ../bench; ip -n xsrv route add 172.31.0.0/24 dev ts0
ip netns exec xsrv sysctl -qw net.ipv4.tcp_congestion_control=${CC:-cubic} net.ipv4.tcp_wmem='4096 65536 8388608'
ip netns exec xsrv python3 reelsrv.py >/dev/null 2>&1 & ip netns exec xsrv ../stock.amd run -c srv.json >$L/srv 2>&1 &
cd ../vm; qemu-system-arm -M virt -cpu cortex-a15 -m 512 -nographic -gdb tcp:127.0.0.1:1234 -kernel k/boot/vmlinuz* -initrd ${RD:-rda.gz} -append "console=ttyAMA0 quiet" -netdev tap,id=n,ifname=tapv,script=no,downscript=no -device virtio-net-device,netdev=n </dev/null > $L/con 2>&1 &
for i in $(seq 60); do grep -aq READY $L/con && break; sleep 1; done
[ "$4" = held ] && python3 holdacks.py 1234 >&2
c(){ cat /sys/class/net/tc0/statistics/$1; }; mount -t sysfs s /sys 2>/dev/null; A=$(c tx_packets) B=$(c rx_packets)
HOST=172.31.0.2 timeout $(($2+25)) python3 ../bench/${PY:-reels.py} $1 $2 $3 2>&1 | tail -2; echo "ACKS client sent $(( $(c tx_packets)-A )) got $(( $(c rx_packets)-B ))"; grep -aE '^panic|^fatal|Oops' $L/con; [ -n "$CON" ] && tail -1 $L/con
