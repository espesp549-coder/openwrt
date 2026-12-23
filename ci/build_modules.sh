#!/bin/bash
# Runs inside ubuntu:18.04 on every push: both builds of xlite_gro.ko, no kernel build.
#   1. device build + G4 static checks (module.sh)  -> out/device/
#   2. test-kernel builds for QEMU (build_xlite.sh) -> out/xlite/
#   3. fake_rmnet.ko for QEMU, when g5/fake_rmnet/ exists -> out/fake/
set -euo pipefail
: "${SRC_PATH:?}" "${OUT_PATH:?}"
export DEBIAN_FRONTEND=noninteractive
if [ -z "${NO_APT:-}" ]; then
  for i in 1 2 3 4 5; do apt-get update -qq && apt-get install -y -qq make bc gcc libc6-dev perl binutils python3 file >/dev/null && break; echo "apt retry $i"; sleep 15; done
fi
export NO_APT=1     # build_xlite.sh and build_hello.sh: packages are already here
CROSS=/work/tc/bin/arm-linux-gnueabi-
echo "== 1 device build"; t=$(date +%s)
tar -xzf /w/cache/devtree.tgz -C /
rm -rf /w/out/device; mkdir -p /w/out/device
bash /w/xlite_gro/module.sh "$SRC_PATH" "$OUT_PATH" "$CROSS" /w/out/device /w/devinfo.txt "${DEVICE_IMAGE:?}" 2>&1 | tee /w/out/device/module-g4.txt
echo "== device build: $(( $(date +%s) - t ))s"
if [ -n "${PROVE:-}" ]; then      # commit message with [fields]
  echo "== kernel check: fields used by r10, and the 12.05.05.00 sources"; apt-get install -y -qq patch xz-utils >/dev/null
  CROSS=$CROSS bash /w/xlite_gro/kcheck/prove.sh /w/cache/v120505.diff.xz /w/out/device/prove /w/out/device/module/xlite_gro_kc.h
fi
echo "== 2 test-kernel build"; t=$(date +%s)
[ -d /w/linux ] && [ -s /w/out/kernel/System.map ] || tar -xzf /w/cache/testkernel.tgz -C /w
bash /w/g5/scripts/build_xlite.sh
echo "== r8 baseline, QEMU only"; XG_SRC=/w/g5/baseline_r8 XG_OUT=/w/out/xlite/r8 bash /w/g5/scripts/build_xlite.sh
if [ ! -f /w/out/hello/hello.ko ]; then bash /w/g5/scripts/build_hello.sh; fi
if [ -f /w/g5/fake_rmnet/fake_rmnet.c ]; then
  echo "== 3 fake_rmnet"; rm -rf /w/out/fake; mkdir -p /w/out/fake; cp /w/g5/fake_rmnet/* /w/out/fake/
  sed -n '/XG_RMNET_BEGIN/,/XG_RMNET_END/p' /w/xlite_gro/xlite_gro.c > /w/out/fake/xg_layout.h   # the very layout xlite_gro uses
  grep -q 'struct rmnet_phys_ep_conf_s' /w/out/fake/xg_layout.h
  [ -f /w/out/fake/Kbuild ] || printf 'obj-m := fake_rmnet.o\nccflags-y := -Wall\n' > /w/out/fake/Kbuild
  make -s -C /w/linux ARCH=arm CROSS_COMPILE=$CROSS LOCALVERSION= M=/w/out/fake modules
fi
echo "== test builds: $(( $(date +%s) - t ))s"; echo "BUILD MODULES: PASS"
