#!/bin/bash
# usage: run_qemu.sh <zImage> <rootfs.ext4> <serial.log> [timeout]
# MACHINE=virt (default) or vexpress (brief's fallback, needs DTB=...).
set -uo pipefail
K=$1; IMG=$2; LOG=$3; TO=${4:-90m}
APPEND="console=ttyAMA0 root=/dev/vda rw rootwait panic=5 oops=panic init=/opt/g5/init.sh log_buf_len=8M ${EXTRA_APPEND:-}"
if [ "${MACHINE:-virt}" = virt ]; then
  M=(-M virt,highmem=off -cpu "${CPU:-cortex-a7}")
else
  M=(-M vexpress-a15 -cpu cortex-a15 -dtb "$DTB")
fi
qemu-system-arm --version | head -1
echo "G5 QEMU: MACHINE=${MACHINE:-virt} CPU=${CPU:-cortex-a7}" | tee "$LOG.machine"
# hang_probe.py: only acts after a soft lockup (samples the PC over the monitor socket)
MON=$(mktemp -u /tmp/g5mon.XXXXXX); : > "$LOG"
# hang hunt groups (R10H<mode><options>, HV<mode><options>): s = without SLUB debugging, j = with host pauses (jitter.sh),
# t = QEMU translation buffer of 64 MB instead of 1 GB
HG=${GROUP:-}; HG=${HG%x[0-9]}; HQ=; JP=
# norandmaps: QEMU keeps one translation per virtual address of a code page. With address randomisation a page of a
# program that ran hundreds of times has a list of thousands; when that page is reused as a kernel stack, QEMU walks the
# list on every write (notdirty_write -> page_collection_lock) and the guest all but stops. Real CPUs have no such path.
# Hang hunt groups keep randomisation (to show the hang) unless they carry the option r.
case $HG in *R10H*r*|HV*r*) APPEND="$APPEND norandmaps" ;; *R10H*|HV*) ;; *) APPEND="$APPEND norandmaps" ;; esac
case $HG in *R10H*|HV*)
  HQ=quick
  case $HG in *s*) APPEND="$APPEND slub_debug=-" ;; esac
  case $HG in *t*) M+=(-accel tcg,tb-size=64) ;; esac
  case $HG in *j*) rm -f "$LOG.pid"; bash "$(dirname "$0")/jitter.sh" "$LOG.pid" "$LOG" & JP=$! ;; esac ;;
esac
python3 -I "$(dirname "$0")/hang_probe.py" "$MON" "$LOG" "$(dirname "$K")/System.map" $HQ > "$LOG.hang" 2>&1 & HP=$!
timeout "$TO" qemu-system-arm "${M[@]}" -smp 1 -m 512 -nographic -monitor "unix:$MON,server,nowait" -no-reboot -pidfile "$LOG.pid" \
  -kernel "$K" -append "$APPEND" \
  -drive if=none,file="$IMG",format=raw,id=d0,cache=unsafe -device virtio-blk-device,drive=d0 </dev/null 2>&1 | tee "$LOG"
rc=${PIPESTATUS[0]}
kill $HP $JP 2>/dev/null; cat "$LOG.hang"
echo "qemu exit code: $rc"
[ $rc = 124 ] && { echo "FAIL: QEMU timed out after $TO (log kept)"; exit 1; }
grep -q '=== G5 END ===' "$LOG" || { echo "FAIL: no G5 END marker in serial log"; exit 1; }
exit 0
