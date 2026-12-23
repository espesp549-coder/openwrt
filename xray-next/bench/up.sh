# up.sh <one-way ms> <loss> <mbit>
cd "$(dirname "$0")"
./link.bin xsrv $1 $2 $3 > link.log 2>&1 & echo $! > pids
for i in $(seq 50); do ip -n xsrv addr show ts0 2>/dev/null | grep -q 10.99.0.2 && break; sleep .1; done; sleep .3
ip netns exec xsrv ${SRV:-./load.bin serve 127.0.0.1:9000} > serve.log 2>&1 & echo $! >> pids
ip netns exec xsrv ../stock.amd run -c srv.json > srv.log 2>&1 & echo $! >> pids
${OLDC:-qemu-arm ../xray.bin} run -c old.json > old.log 2>&1 & echo $! > old.pid
${QEMU-qemu-arm} ${NEW:-../v3.arm} run -c new.json > new.log 2>&1 & echo $! > new.pid
${RACE:-../v3.race} run -c race.json > race.log 2>&1 & echo $! > race.pid
sleep 3
