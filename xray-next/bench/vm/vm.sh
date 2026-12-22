# vm.sh up|down : a 3.16 ARM kernel in a virtual machine as the client, behind the same link
cd "$(dirname "$0")" # next to bench/, see README
if [ $1 = down ]; then kill $(cat pids); sleep .5; ip netns del xsrv; ip link del tapv; sysctl -qw net.ipv4.ip_forward=$(cat fwd); exit; fi
cat /proc/sys/net/ipv4/ip_forward > fwd; sysctl -qw net.ipv4.ip_forward=1
ip tuntap add tapv mode tap; ip addr add 172.31.0.1/24 dev tapv; ip link set tapv up
cd ../bench; ./link.bin xsrv ${RTT2:-25} 0 40 >/dev/null 2>&1 & echo $! > ../vm/pids; cd ../bench 2>/dev/null; sleep 1.5
ip -n xsrv route add 172.31.0.0/24 via 10.99.0.1 2>/dev/null || ip -n xsrv route add 172.31.0.0/24 dev ts0
ip netns exec xsrv sysctl -qw net.ipv4.tcp_congestion_control=cubic net.ipv4.tcp_wmem='4096 65536 8388608'
ip netns exec xsrv ${SRV:-python3 pingsrv.py} >/dev/null 2>&1 & echo $! >> ../vm/pids
ip netns exec xsrv ../stock.amd run -c srv.json >srv.log 2>&1 & echo $! >> ../vm/pids
cd ../vm; qemu-system-arm -M virt -cpu cortex-a15 -m 512 -nographic -kernel k/boot/vmlinuz* -initrd rd.gz -append "console=ttyAMA0 quiet" -netdev tap,id=n,ifname=tapv,script=no,downscript=no -device virtio-net-device,netdev=n </dev/null > console.log 2>&1 & echo $! >> ../vm/pids
