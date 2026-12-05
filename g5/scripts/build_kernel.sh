#!/bin/bash
# Runs inside ubuntu:18.04 with the repo at /w and the toolchain at /work/tc.
# Expects the vanilla tree (no .git) at /w/linux. Writes /w/out/kernel/.
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive
apt-get update -qq && apt-get install -y -qq make bc gcc perl python3 file cpio xz-utils >/dev/null
CROSS=/work/tc/bin/arm-linux-gnueabi-
OUT=/w/out/kernel; mkdir -p "$OUT"
cd /w/linux
test ! -e .git || { echo "FAIL: .git present, LOCALVERSION_AUTO would add '+'"; exit 1; }
MK="make ARCH=arm CROSS_COMPILE=$CROSS LOCALVERSION="
$MK multi_v7_defconfig
ARCH=arm CROSS_COMPILE=$CROSS scripts/kconfig/merge_config.sh -m .config /w/g5/kernel/fragment.config /w/g5/kernel/extra.config
$MK olddefconfig
cp .config "$OUT/config.after_olddefconfig"
$MK KBUILD_BUILD_TIMESTAMP='Mon Jan 1 00:00:00 UTC 2024' -j"$(nproc)" zImage modules dtbs 2>&1 | tee "$OUT/build.log" | tail -5
REL=$($MK -s kernelrelease)
echo "kernelrelease: [$REL]" | tee "$OUT/kernelrelease.txt"
[ "$REL" = "3.18.31" ] || { echo "FAIL: kernelrelease is not 3.18.31"; exit 1; }
cp .config "$OUT/config"; cp System.map vmlinux "$OUT/"; cp arch/arm/boot/zImage "$OUT/"
cp arch/arm/boot/dts/vexpress-v2p-ca15-tc1.dtb "$OUT/" 2>/dev/null || true
# the UTS version the guest will report (gen_fp.py needs it exactly)
grep UTS_VERSION include/generated/compile.h | tee "$OUT/uts_version.txt"
${CROSS}gcc --version | head -1 > "$OUT/gcc_version.txt"
