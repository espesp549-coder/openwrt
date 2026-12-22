# jump.sh <port...>: jump during one download per port, each in a fresh virtual machine; the link changes 12 s after READY
cd "$(dirname "$0")"; export JUMP_S JUMP_MS RATE2 HOST=172.31.0.2
for p in "$@"; do s=$(date +%s); bash vm.sh up; for i in $(seq 40); do grep -aq READY console.log && break; sleep 1; done; sleep 1
while [ $(( $(date +%s)-s )) -lt $((${JUMP_S%.*}-9)) ]; do sleep .5; done
echo "$p: $(timeout 40 python3 ../bench/rate.py $p ${SEC:-22} 2>&1 | tail -1)"; bash vm.sh down; done
