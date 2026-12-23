# many.sh <n> <offset> <sec> <kbit> name=binary[,ENV=..]... : n runs of each side by side, averages
n=$1; shift; o=$1 s=$2 k=$3; shift 3; D=$(mktemp -d)
for v in "$@"; do nm=${v%%=*}; r=${v#*=}; b=${r%%,*}; e=; [ "$b" != "$r" ] && e=${r#*,}
for i in $(seq $n); do (SEED=$((i+${S0:-0})) PHASE=$(( (i+${S0:-0})*29%48 )).$((i%10)) TAILN=2 env $(echo $e | tr , ' ') bash reels.sh $b $o $s $k > $D/$nm.$i 2>/dev/null) & done; done; wait
for v in "$@"; do nm=${v%%=*}; cat $D/$nm.* | awk -v n=$nm '/^RAW/{c++;l=l" "$2;a+=$2;b+=$3;if($4>m)m=$4;w+=$4;d+=$5;e+=$6;f+=$7;g+=$8}END{printf "%-8s runs %d | stalled %.1f s in %.1f | piece p50 %.2f p90 %.2f worst avg %.2f max %.2f | start %.2f | other %.1f | each:%s\n",n,c,a/c,b/c,e/c,d/c,w/c,m,f/c,g/c,l}'; done; rm -r $D
