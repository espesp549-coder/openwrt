#!/bin/sh
# cpu_snapshot.sh           -> "<epoch> cpu user nice system idle iowait irq softirq steal ..." from /proc/stat
# cpu_snapshot.sh diff A B  -> user/sys/softirq/idle deltas in jiffies (HZ=100) between two saved snapshots
if [ "$1" = diff ]; then
  paste -d' ' "$2" "$3" | awk '{n=NF/2; printf "secs=%d user=%d sys=%d softirq=%d idle=%d\n", $(n+1)-$1, $(n+3)-$3, $(n+5)-$5, $(n+9)-$9, $(n+6)-$6}'
else
  echo "$(date +%s) $(grep '^cpu ' /proc/stat)"
fi
