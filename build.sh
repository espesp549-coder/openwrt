#!/bin/bash
# G0: download the GPL archive, find the 3.18.31 kernel tree, build vmlinux
# with the device config and the chosen gcc 4.9 toolchain, compare System.map
# with the device kallsyms. Writes everything to g0-out/.
set -euo pipefail
mkdir -p g0-out /work
apt-get update -qq >/dev/null
DEBIAN_FRONTEND=noninteractive apt-get install -y -qq curl xz-utils bzip2 make bc python3 gcc libc6-dev file git cpio perl >/dev/null
OUT=/w/g0-out

echo "== GPL archive: $GPL_URL"
curl -fL --retry 3 -o /work/gpl.tgz "$GPL_URL"
sha256sum /work/gpl.tgz | tee $OUT/gpl.sha256
ls -l /work/gpl.tgz
mkdir -p /work/gpl && tar -xf /work/gpl.tgz -C /work/gpl
# Netgear archives often nest archives: unpack the ones that look like a kernel
find /work/gpl -type f | sed 's|/work/gpl/||' > $OUT/gpl-files.txt
for a in $(grep -iE '(kernel|linux)[^/]*\.(tar\.gz|tgz|tar\.bz2|tar\.xz|tar)$' $OUT/gpl-files.txt || true); do
  echo "unpacking nested $a"; mkdir -p "/work/nested/$(basename $a)"; tar -xf "/work/gpl/$a" -C "/work/nested/$(basename $a)" || true
done
KDIR=""
for mk in $(find /work/gpl /work/nested -name Makefile -path '*' 2>/dev/null | xargs grep -l '^SUBLEVEL = 31' 2>/dev/null); do
  d=$(dirname $mk)
  if grep -q '^VERSION = 3' $mk && grep -q '^PATCHLEVEL = 18' $mk && [ -d $d/arch/arm ]; then KDIR=$d; break; fi
done
[ -n "$KDIR" ] || { echo "G0 FAIL: no 3.18.31 ARM kernel tree in the archive"; grep -iE 'kernel|linux' $OUT/gpl-files.txt | head -50; exit 2; }
echo "== kernel tree: $KDIR" | tee $OUT/kdir.txt
ls $KDIR | tee -a $OUT/kdir.txt
[ -d $KDIR/.git ] && echo "WARNING: tree is a git checkout (LOCALVERSION_AUTO adds a suffix)"
test -d $KDIR/drivers/net/ethernet/msm/rmnet_data -o -d $KDIR/net/rmnet_data && echo "rmnet_data present" || echo "rmnet_data dir not found (check)"

echo "== toolchain: $TOOLCHAIN"
case "$TOOLCHAIN" in
  linaro-14.09) TC=https://releases.linaro.org/archive/14.09/components/toolchain/binaries/gcc-linaro-arm-linux-gnueabihf-4.9-2014.09_linux.tar.xz ;;
  linaro-14.11) TC=https://releases.linaro.org/archive/14.11/components/toolchain/binaries/arm-linux-gnueabi/gcc-linaro-4.9-2014.11-x86_64_arm-linux-gnueabi.tar.xz ;;
  linaro-15.01) TC=https://releases.linaro.org/archive/15.01/components/toolchain/binaries/arm-linux-gnueabi/gcc-linaro-4.9-2015.01-x86_64_arm-linux-gnueabi.tar.xz ;;
  *) echo "unknown toolchain"; exit 2 ;;
esac
curl -fL --retry 3 -o /work/tc.tar.xz "$TC"
echo "$TC" > $OUT/toolchain.txt; sha256sum /work/tc.tar.xz | tee -a $OUT/toolchain.txt
mkdir -p /work/tc && tar -xf /work/tc.tar.xz -C /work/tc --strip-components=1
CC_PREFIX=$(ls /work/tc/bin/*-gcc | head -1); CROSS=${CC_PREFIX%gcc}
${CROSS}gcc --version | head -1 | tee -a $OUT/toolchain.txt

echo "== config"
awk '/^== config/{f=1;next} /^== exported/{f=0} f' /w/g0/devinfo.txt > /work/device.config
cp $KDIR/.config $OUT/tree-dotconfig-before 2>/dev/null || true
cp /work/device.config $KDIR/.config
cd $KDIR
make ARCH=arm CROSS_COMPILE=$CROSS LOCALVERSION= olddefconfig >/dev/null
diff <(grep -E '^(CONFIG_|# CONFIG_)' /work/device.config | sort) <(grep -E '^(CONFIG_|# CONFIG_)' .config | sort) > $OUT/config-diff.txt || true
echo "config lines changed by olddefconfig: $(grep -c '^[<>]' $OUT/config-diff.txt || true)"
KR=$(make -s ARCH=arm CROSS_COMPILE=$CROSS LOCALVERSION= kernelrelease); echo "kernelrelease: $KR" | tee $OUT/kernelrelease.txt
[ "$KR" = "3.18.31" ] || echo "WARNING: kernelrelease is not exactly 3.18.31"

echo "== build vmlinux"
make ARCH=arm CROSS_COMPILE=$CROSS LOCALVERSION= KBUILD_BUILD_USER=ntgrbuild KBUILD_BUILD_HOST=ntgrbc-fwbuild2 \
  KBUILD_BUILD_VERSION=1 KBUILD_BUILD_TIMESTAMP='Fri Oct 12 12:15:16 PDT 2018' \
  -j$(nproc) vmlinux > $OUT/build.log 2>&1 || { tail -80 $OUT/build.log; echo "G0 FAIL: vmlinux did not build"; exit 3; }
cp System.map $OUT/System.map
strings vmlinux | grep -m1 '^Linux version' | tee $OUT/banner.txt

echo "== compare"
python3 /w/g0/compare.py /w/g0/kallsyms.txt System.map | tee $OUT/G0-compare.md
exit ${PIPESTATUS[0]}
