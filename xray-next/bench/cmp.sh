# cmp.sh <pages> <gap ms> <port offsets...>
cd "$(dirname "$0")"; P=$1; G=$2; shift 2
cpu(){ awk '{print ($14+$15)*10}' /proc/$(cat $1.pid)/stat; }
o0=$(cpu old); n0=$(cpu new); w=
for p in $*; do for v in old:20000 new:21000; do
 ./load.bin page 127.0.0.1:$((${v#*:}+p)) $P $G > r.${v%:*}.$p 2>&1 & w="$w $!"; done; done; wait $w
for p in $*; do for v in old new; do echo "[$p] $v: $(tr '\n' ' ' < r.$v.$p | tail -c 260)"; done; done
echo "cpu ms (all offsets): old $(( $(cpu old)-o0 )) new $(( $(cpu new)-n0 ))"
