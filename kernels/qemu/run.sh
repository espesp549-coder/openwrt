#!/bin/bash
# run.sh <zImage> <xlite_gro.ko> load|refuse <busybox> <net>: one boot in QEMU (Cortex-A7, one core)
set -eu; T=$(mktemp -d); mkdir -p $T/{bin,proc,sys,dev,tmp}; cp "$4" $T/bin/busybox; cp "$5" $T/bin/net; cp "$2" $T/xlite_gro.ko; cp "$(dirname "$0")/init" $T/init; [ -z "${PRE:-}" ] || cp "$PRE" $T/precheck.sh; chmod 755 $T/init $T/bin/*
for a in $(cat "$(dirname "$0")/applets"); do ln -s busybox $T/bin/$a; done; mknod $T/dev/console c 5 1
(cd $T; find . | cpio -o -H newc --quiet | gzip -1) > $T.gz
timeout ${LIMIT:-240} qemu-system-arm -M virt,highmem=off -cpu cortex-a7 -m 512 -nographic -no-reboot -kernel "$1" -initrd $T.gz -append "console=ttyAMA0 panic=5 oops=panic loglevel=4 kc=$3" </dev/null 2>&1 | tr -d '\r'; rm -rf $T $T.gz
