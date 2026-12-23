#!/bin/bash
# Runs inside ubuntu:18.04 with the repo at /w and the toolchain at /work/tc.
# Expects the vanilla tree (no .git) at /w/linux. Writes /w/out/kernel/.
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive
for i in 1 2 3 4 5; do apt-get update -qq && apt-get install -y -qq make bc gcc perl python3 file cpio xz-utils >/dev/null && break; echo "apt retry $i"; sleep 15; done  # transient DNS in docker
CROSS=/work/tc/bin/arm-linux-gnueabi-
OUT=/w/out/kernel; mkdir -p "$OUT"
cd /w/linux
test ! -e .git || { echo "FAIL: .git present, LOCALVERSION_AUTO would add '+'"; exit 1; }
MK="make ARCH=arm CROSS_COMPILE=$CROSS LOCALVERSION="
# Vanilla 3.18 bug with CONFIG_SMP off and CONFIG_ARM_PSCI on (needed for poweroff on virt):
# asm/psci.h gives a static inline psci_init() unless SMP is set, and psci.c defines it again
# ("redefinition of 'psci_init'"). Test kernel only: make the header depend on ARM_PSCI alone.
H=arch/arm/include/asm/psci.h
if grep -q "defined(CONFIG_SMP) && defined(CONFIG_ARM_PSCI)" $H; then
  sed -i 's/defined(CONFIG_SMP) && defined(CONFIG_ARM_PSCI)/defined(CONFIG_ARM_PSCI)/' $H
  echo "psci.h patched (UP + PSCI)"; grep -n "CONFIG_ARM_PSCI" $H
fi
$MK multi_v7_defconfig
ARCH=arm CROSS_COMPILE=$CROSS scripts/kconfig/merge_config.sh -m .config /w/g5/kernel/fragment.config /w/g5/kernel/extra.config
$MK olddefconfig
cp .config "$OUT/config.after_olddefconfig"
# Full log to build.log. On failure, print the real errors (with -j the last lines are
# usually other jobs finishing), then rerun once with -j1 so the failing file is last.
if ! $MK KBUILD_BUILD_VERSION=1 KBUILD_BUILD_TIMESTAMP='Mon Jan 1 00:00:00 UTC 2024' -j"$(nproc)" ${G5_TARGETS:-zImage modules dtbs} > "$OUT/build.log" 2>&1; then
  echo "== first errors (build.log)"
  grep -n -m 30 -E "error:|Error [0-9]|undefined reference|No rule to make|\*\*\*" "$OUT/build.log" || true
  echo "== rerun -j1 (last 40 lines)"
  $MK KBUILD_BUILD_VERSION=1 KBUILD_BUILD_TIMESTAMP='Mon Jan 1 00:00:00 UTC 2024' -j1 ${G5_TARGETS:-zImage modules dtbs} > "$OUT/build-j1.log" 2>&1 || { tail -40 "$OUT/build-j1.log"; exit 2; }
fi
tail -3 "$OUT/build.log"
REL=$($MK -s kernelrelease)
echo "kernelrelease: [$REL]" | tee "$OUT/kernelrelease.txt"
[ "$REL" = "3.18.31" ] || { echo "FAIL: kernelrelease is not 3.18.31"; exit 1; }
cp .config "$OUT/config"; cp System.map vmlinux "$OUT/"; cp arch/arm/boot/zImage arch/arm/boot/Image "$OUT/"
cp arch/arm/boot/dts/vexpress-v2p-ca15-tc1.dtb "$OUT/" 2>/dev/null || true
# the UTS version the guest will report (gen_fp.py needs it exactly)
grep UTS_VERSION include/generated/compile.h | tee "$OUT/uts_version.txt"
${CROSS}gcc --version | head -1 > "$OUT/gcc_version.txt"
