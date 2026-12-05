#!/bin/bash
# G0: download the GPL archive, find the 3.18.31 kernel tree, build vmlinux
# with the device config and the chosen gcc 4.9 toolchain, compare System.map
# with the device kallsyms. Writes everything to g0-out/.
set -euo pipefail
mkdir -p g0-out /work
apt-get update -qq >/dev/null
DEBIAN_FRONTEND=noninteractive apt-get install -y -qq curl xz-utils bzip2 make bc python3 python gcc libc6-dev file git cpio perl >/dev/null
command -v python2 >/dev/null || ln -sf /usr/bin/python2.7 /usr/bin/python2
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
# The device banner says "gcc version 4.9.2 (GCC)": plain GNU gcc 4.9.2 (as Yocto builds it),
# not Linaro. fsf-4.9.2 builds that compiler (C only, no libc: the kernel needs neither).
gnu_get() { # file -> /work/src/file, from the first GNU mirror that serves it
  for m in https://ftp.gnu.org/gnu https://ftpmirror.gnu.org https://mirrors.kernel.org/gnu; do
    if curl -fL --retry 2 -o /work/src/$2 "$m/$1/$2" && bzip2 -t /work/src/$2 2>/dev/null; then echo "$m/$1/$2" >> $OUT/toolchain.txt; sha256sum /work/src/$2 | tee -a $OUT/toolchain.txt; return 0; fi
  done
  echo "G0 STOP: no GNU mirror served $2"; exit 4
}
if [ "$TOOLCHAIN" = fsf-4.9.2 ]; then
  DEBIAN_FRONTEND=noninteractive apt-get install -y -qq g++ libgmp-dev libmpfr-dev libmpc-dev >/dev/null
  mkdir -p /work/src /work/tc; : > $OUT/toolchain.txt
  gnu_get binutils binutils-2.25.tar.bz2
  gnu_get gcc/gcc-4.9.2 gcc-4.9.2.tar.bz2
  cd /work/src && tar -xjf binutils-2.25.tar.bz2 && tar -xjf gcc-4.9.2.tar.bz2
  # Host-only fixes so gcc 4.9 builds with the newer host gcc 7. They change how the
  # compiler itself is compiled, not the code it generates for the kernel.
  python3 -c "import sys;p=sys.argv[1];t=open(p).read();open(p,'w').write(t.replace(\"xloc.file == '\\\\0'\",\"xloc.file[0] == '\\\\0'\"))" gcc-4.9.2/gcc/ubsan.c
  export CFLAGS="-O2 -fgnu89-inline" CXXFLAGS="-O2 -std=gnu++98 -fpermissive"
  mkdir -p bb && cd bb && ../binutils-2.25/configure --target=arm-linux-gnueabi --prefix=/work/tc --disable-nls --disable-werror >/work/src/bb.log 2>&1 \
    && make -j$(nproc) MAKEINFO=true >>/work/src/bb.log 2>&1 && make install MAKEINFO=true >>/work/src/bb.log 2>&1 \
    || { tail -40 /work/src/bb.log; cp /work/src/bb.log $OUT/; echo "G0 STOP: binutils 2.25 did not build"; exit 4; }
  export PATH=/work/tc/bin:$PATH
  cd /work/src && mkdir -p gb && cd gb && ../gcc-4.9.2/configure --target=arm-linux-gnueabi --prefix=/work/tc \
    --enable-languages=c --without-headers --disable-nls --disable-shared --disable-threads --disable-multilib \
    --disable-libssp --disable-libgomp --disable-libquadmath --disable-libatomic --disable-libitm --disable-libsanitizer \
    --disable-werror >/work/src/gb.log 2>&1 \
    && make -j$(nproc) all-gcc MAKEINFO=true >>/work/src/gb.log 2>&1 && make install-gcc MAKEINFO=true >>/work/src/gb.log 2>&1 \
    || { grep -n -m 20 -E "error:|Error [0-9]" /work/src/gb.log || true; tail -40 /work/src/gb.log; cp /work/src/gb.log $OUT/; echo "G0 STOP: gcc 4.9.2 did not build"; exit 4; }
  unset CFLAGS CXXFLAGS
else
# releases.linaro.org/archive now redirects to a contact page (HTML, not xz),
# so try mirrors in order and accept only a file that really is xz.
L=components/toolchain/binaries
case "$TOOLCHAIN" in
  linaro-14.11) P=archive/14.11/$L/arm-linux-gnueabi/gcc-linaro-4.9-2014.11-x86_64_arm-linux-gnueabi.tar.xz ;;
  linaro-15.01) P=archive/15.01/$L/arm-linux-gnueabi/gcc-linaro-4.9-2015.01-x86_64_arm-linux-gnueabi.tar.xz ;;
  linaro-2017.01) P=$L/4.9-2017.01/arm-linux-gnueabi/gcc-linaro-4.9.4-2017.01-x86_64_arm-linux-gnueabi.tar.xz ;;
  *) echo "unknown toolchain $TOOLCHAIN (use fsf-4.9.2, linaro-14.11, linaro-15.01 or linaro-2017.01)"; exit 2 ;;
esac
TC=""
for base in https://releases.linaro.org https://releases-ie.linaro.org \
            https://web.archive.org/web/2019id_/https://releases.linaro.org; do
  echo "trying $base/$P"
  if curl -fL --retry 2 -o /work/tc.tar.xz "$base/$P" && xz -t /work/tc.tar.xz 2>/dev/null; then TC="$base/$P"; break; fi
  echo "  not a valid xz archive: $(file -b /work/tc.tar.xz 2>/dev/null | cut -c1-60)"
done
[ -n "$TC" ] || { echo "G0 STOP: no mirror served the $TOOLCHAIN toolchain"; exit 4; }
echo "$TC" > $OUT/toolchain.txt; sha256sum /work/tc.tar.xz | tee -a $OUT/toolchain.txt
mkdir -p /work/tc && tar -xf /work/tc.tar.xz -C /work/tc --strip-components=1
fi
set -- /work/tc/bin/*-gcc; CC_PREFIX=$1; CROSS=${CC_PREFIX%gcc}
${CROSS}gcc --version | sed -n 1p | tee -a $OUT/toolchain.txt

echo "== config"
awk '/^== config/{f=1;next} /^== exported/{f=0} f' /w/g0/devinfo.txt > /work/device.config
cp $KDIR/.config $OUT/tree-dotconfig-before 2>/dev/null || true
# Build out of tree (O=), like vendor builds do: Kbuild then adds -I<source dir> for every
# directory, which this GPL tree relies on (trace headers, usb gadget configfs.h).
# Include paths change where headers are found, not the generated code.
cd $KDIR
make ARCH=arm mrproper >/dev/null
KO=/work/out; mkdir -p $KO
cp /work/device.config $KO/.config
make ARCH=arm CROSS_COMPILE=$CROSS O=$KO LOCALVERSION= olddefconfig >/dev/null
diff <(grep -E '^(CONFIG_|# CONFIG_)' /work/device.config | sort) <(grep -E '^(CONFIG_|# CONFIG_)' $KO/.config | sort) > $OUT/config-diff.txt || true
echo "config lines changed by olddefconfig: $(grep -c '^[<>]' $OUT/config-diff.txt || true)"
# O= builds may add "make[1]: Entering directory" lines; keep only the version line
KR=$(make -s ARCH=arm CROSS_COMPILE=$CROSS O=$KO LOCALVERSION= kernelrelease 2>/dev/null | grep -E '^[0-9]+\.[0-9]+' | tail -1 || true); echo "kernelrelease: $KR" | tee $OUT/kernelrelease.txt
[ "$KR" = "3.18.31" ] || echo "WARNING: kernelrelease is not exactly 3.18.31"

echo "== fix trace include paths"
# Some Qualcomm trace headers use "#define TRACE_INCLUDE_PATH ." and need -I$(src).
# Adding an include path only changes where the header is found, not the generated code.
grep -rl --include='*.h' -E '^#define[[:space:]]+TRACE_INCLUDE_PATH[[:space:]]+\.[[:space:]]*$' drivers net 2>/dev/null | xargs -r -n1 dirname | sort -u | while read d; do
  [ -f "$d/Makefile" ] && ! grep -q 'xlite-g0 trace fix' "$d/Makefile" && printf '\n# xlite-g0 trace fix\nccflags-y += -I$(src)\n' >> "$d/Makefile" && echo "$d" | tee -a $OUT/trace-fix.txt || true
done || true
echo "== build vmlinux"
# Qualcomm's scripts/gcc-wrapper.py turns warnings it does not know into errors ("error, forbidden warning").
# It only runs gcc and reads its messages, so calling gcc directly builds the same code.
grep -q 'gcc-wrapper' Makefile && echo "gcc-wrapper bypassed (CC=${CROSS}gcc)" | tee $OUT/cc-note.txt
make ARCH=arm CROSS_COMPILE=$CROSS CC=${CROSS}gcc O=$KO LOCALVERSION= KBUILD_BUILD_USER=ntgrbuild KBUILD_BUILD_HOST=ntgrbc-fwbuild2 \
  KBUILD_BUILD_VERSION=1 KBUILD_BUILD_TIMESTAMP='Fri Oct 12 12:15:16 PDT 2018' \
  -j$(nproc) vmlinux > $OUT/build.log 2>&1 || { echo "== first errors"; grep -n -m 20 -E "error:|error, forbidden|forbidden warning|Error [0-9]|No such file|not found|warnings being treated|\*\*\*" $OUT/build.log || true; tail -30 $OUT/build.log; echo "G0 FAIL: vmlinux did not build"; exit 3; }
cp $KO/System.map $OUT/System.map
# no grep -m1 here: it would close the pipe early, and pipefail would stop the script
BANNER=$(strings $KO/vmlinux | grep '^Linux version' || true); echo "${BANNER%%$'\n'*}" | tee $OUT/banner.txt

echo "== compare"
python3 /w/g0/compare.py /w/g0/kallsyms.txt $KO/System.map | tee $OUT/G0-compare.md
exit ${PIPESTATUS[0]}
