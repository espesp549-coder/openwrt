# cpu4.sh <binary>...: CPU ms of each for the same work, three rounds in turn
bash up.sh 5 0 500; kill $(cat race.pid old.pid new.pid); sleep .5; i=0; N=; 
for B in "$@"; do i=$((i+1)); b=$((30000+i*1000))
 sed "s/\"port\": 21\([0-9][0-9][0-9]\)/\"port\": $((b/1000))\1/g; s/{\"loglevel\": \"warning\"}/{\"loglevel\": \"warning\", \"access\": \"none\"}/" new.json > pf$i.json
 qemu-arm $B run -c pf$i.json >pf$i.log 2>&1 & echo $! >> pids; P[$i]=$!; done; sleep 4
cpu(){ awk '{print ($14+$15)*10}' /proc/$1/stat; }
for t in "page 1 14" "page 2 14" "page 11 5" "bulk 2" "bulk 11" "bulk 12"; do set -- $t; echo -n "$t:"
 for r in 1 2 3 4 5; do for j in $(seq $i); do a=$(cpu ${P[$j]}); p=127.0.0.1:$((30000+j*1000+$2))
  if [ $1 = page ]; then o=$(timeout 40 ./load.bin page $p $3 20 2>&1); else o=$(timeout 40 ./load.bin bulk $p 2 1000 $([ $2 = 2 ] && echo 40000000 || echo 8000000) 2>&1); fi
  case "$o" in *"errors 0"*) ;; *) echo "ERR $o";; esac
  sleep .1; T[$j]="${T[$j]} $(( $(cpu ${P[$j]})-a ))"; done; done
 for j in $(seq $i); do echo -n "  [$j]$(echo ${T[$j]} | tr ' ' '\n' | sort -n | sed -n 3p)"; T[$j]=; done; echo; done
for j in $(seq $i); do echo "[$j] context switches: $(cat /proc/${P[$j]}/task/*/status | awk '/ctxt/{s+=$2}END{print s}') rss $(grep RssAnon /proc/${P[$j]}/status | tr -s "\t ")"; done
bash down.sh; ip netns del xsrv
