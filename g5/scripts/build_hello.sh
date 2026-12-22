#!/bin/bash
# Runs inside ubuntu:18.04. Builds hello.ko against /w/linux with the same $CROSS.
set -euo pipefail
[ -n "${NO_APT:-}" ] || { for i in 1 2 3 4 5; do apt-get update -qq && apt-get install -y -qq make gcc perl binutils >/dev/null && break; echo "apt retry $i"; sleep 15; done; }
CROSS=/work/tc/bin/arm-linux-gnueabi-
B=/w/out/hello; rm -rf "$B"; mkdir -p "$B"; cp /w/g5/hello/hello.c /w/g5/hello/Kbuild "$B"/
make -C /w/linux ARCH=arm CROSS_COMPILE=$CROSS LOCALVERSION= M="$B" modules
VM=$(strings "$B/hello.ko" | grep '^vermagic=')
echo "$VM" | tee "$B/vermagic.txt"
sha256sum "$B/hello.ko" | tee "$B/hello.ko.sha256"
# The kernel writes vermagic with a trailing space ("... p2v8 "), as G4 also saw on the
# device module: compare without trailing spaces.
VMT=$(echo "$VM" | sed 's/[[:space:]]*$//')
[ "$VMT" = "vermagic=3.18.31 preempt mod_unload ARMv7 p2v8" ] || { echo "FAIL: unexpected vermagic [$VM]"; exit 1; }
echo "vermagic OK"
