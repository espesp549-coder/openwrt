#!/bin/bash
# Runs inside ubuntu:18.04. Builds hello.ko against /w/linux with the same $CROSS.
set -euo pipefail
apt-get update -qq && apt-get install -y -qq make gcc perl binutils >/dev/null
CROSS=/work/tc/bin/arm-linux-gnueabi-
B=/w/out/hello; rm -rf "$B"; mkdir -p "$B"; cp /w/g5/hello/hello.c /w/g5/hello/Kbuild "$B"/
make -C /w/linux ARCH=arm CROSS_COMPILE=$CROSS LOCALVERSION= M="$B" modules
VM=$(strings "$B/hello.ko" | grep '^vermagic=')
echo "$VM" | tee "$B/vermagic.txt"
sha256sum "$B/hello.ko" | tee "$B/hello.ko.sha256"
[ "$VM" = "vermagic=3.18.31 preempt mod_unload ARMv7 p2v8" ] || { echo "FAIL: unexpected vermagic"; exit 1; }
