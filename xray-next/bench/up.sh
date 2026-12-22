# up.sh <one-way ms> <loss> <mbit>
cd "$(dirname "$0")"
./link.bin xsrv $1 $2 $3 > link.log 2>&1 & echo $! > pids
for i in $(seq 50); do ip -n xsrv addr show ts0 2>/dev/null | grep -q 10.99.0.2 && break; sleep .1; done; sleep .3
ip netns exec xsrv ./load.bin serve 127.0.0.1:9000 > serve.log 2>&1 & echo $! >> pids
ip netns exec xsrv ${SERVER:?a stock xray for this machine} run -c srv.json > srv.log 2>&1 & echo $! >> pids
qemu-arm ${OLD:-../../xray} run -c old.json > old.log 2>&1 & echo $! > old.pid
qemu-arm ${NEW:-../xray} run -c new.json > new.log 2>&1 & echo $! > new.pid
sleep 3
