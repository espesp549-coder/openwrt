# two.sh <port offsets> <loads...>: original and new, in the virtual machine. SEC
cd "$(dirname "$0")"; OFF=$1; shift
bash vm.sh up; for i in $(seq 40); do grep -aq READY console.log && break; sleep 1; done; sleep 1; export HOST=172.31.0.2; cd ../bench
for o in $OFF; do for l in "$@"; do for v in old:20000 new:21000; do echo "[$o] $l ${v%:*} $(timeout 40 python3 ping.py $((${v#*:}+o)) ${l%,*} ${l#*,} ${SEC:-5} 2>&1 | tail -1)"; sleep 1.5; done; done; done
echo "crash $(grep -aciE '^panic|oops' ../vm/console.log)"; cd ../vm; bash vm.sh down
