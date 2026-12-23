# manyvm.sh <n> <sec> <kbit> <offset>: n runs each of the old core with normal ACKs, with held ones, and the new core with held ones
D=$(mktemp -d); for i in $(seq $1); do k=$((i+${S0:-0})); export SEED=$k PHASE=$((k*29%48)).$((k%10))
bash vmreels.sh $((20000+$4)) $2 $3 >$D/old.$i 2>/dev/null & bash vmreels.sh $((20000+$4)) $2 $3 held >$D/old_held.$i 2>/dev/null & bash vmreels.sh $((21000+$4)) $2 $3 held >$D/new_held.$i 2>/dev/null & done; wait
for v in old old_held new_held; do cat $D/$v.* | awk -v n=$v '/^RAW/{c++;l=l" "$2;a+=$2;d+=$5;e+=$6;f+=$7;w+=$4}/^ACKS/{k+=$4}/panic|fatal|Oops/{print}END{printf "%-9s runs %d | stalled %.1f s | piece p50 %.2f p90 %.2f worst %.2f | start %.2f | acks %d | each%s\n",n,c,a/c,e/c,d/c,w/c,f/c,k/c,l}'; done; rm -r $D
