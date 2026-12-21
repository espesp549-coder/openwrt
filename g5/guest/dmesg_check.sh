#!/bin/sh
# dmesg_check.sh start <id>  : write a marker to the kernel log
# Pattern: brief 5.5 plus (approved addition, outside the brief) rcu_preempt stalls, RT throttling, hrtimer interrupt took.
# dmesg_check.sh check <id>  : PASS/FAIL on the log since that marker (FAIL on any match)
PAT='local_softirq_pending|BUG:|kernel BUG|Oops|WARNING:|soft lockup|softlockup|hung_task|INFO: task|waiting for .* to become free|scheduling while atomic|sleeping function called|Unable to handle kernel|rcu_preempt detected stalls|RT throttling|hrtimer: interrupt took'
case "$1" in
  start) echo "G5MARK start $2" > /dev/kmsg ;;
  check)
    hits=$(dmesg | awk -v m="G5MARK start $2" 'index($0,m){on=1;next} on' | grep -v G5MARK | grep -E "$PAT")
    if [ -n "$hits" ]; then echo "DMESG_CHECK $2: FAIL"; echo "$hits"; exit 1; fi
    echo "DMESG_CHECK $2: PASS (no match since marker)" ;;
  *) echo "usage: $0 start|check <id>"; exit 2 ;;
esac
