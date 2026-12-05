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
# SRC_PATH (optional): put the tree at this absolute path before building, so __FILE__
# strings carry the same prefix as the device build. A real directory is used (not a
# symlink), because make takes the physical path for srctree.
if [ -n "${SRC_PATH:-}" ]; then
  case "$SRC_PATH" in /*) ;; *) echo "G0 STOP: SRC_PATH must be absolute"; exit 2;; esac
  mkdir -p "$(dirname "$SRC_PATH")"; [ ! -e "$SRC_PATH" ] || { echo "G0 STOP: $SRC_PATH already exists"; exit 2; }
  mv "$KDIR" "$SRC_PATH"; KDIR="$SRC_PATH"; echo "tree moved to SRC_PATH=$KDIR"
fi
echo "== kernel tree: $KDIR" | tee $OUT/kdir.txt
# The lab quoted vanilla v3.18.31 for these files: record whether this tree's copies differ.
for f in scripts/kallsyms.c scripts/link-vmlinux.sh include/asm-generic/vmlinux.lds.h scripts/gen_initramfs_list.sh usr/gen_init_cpio.c; do
  sha256sum "$KDIR/$f" | sed "s|$KDIR/||" >> $OUT/sources.sha256 || true
  if curl -fsL --retry 2 -o /work/vanilla.tmp "https://raw.githubusercontent.com/gregkh/linux/v3.18.31/$f"; then
    if cmp -s /work/vanilla.tmp "$KDIR/$f"; then echo "$f: same as vanilla v3.18.31"; else echo "$f: DIFFERS from vanilla v3.18.31"; diff -u /work/vanilla.tmp "$KDIR/$f" >> $OUT/vanilla-diff.txt || true; fi
  else echo "$f: vanilla copy not downloadable"; fi
done | tee $OUT/vanilla-check.txt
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
KO=${OUT_PATH:-/work/out}; case "$KO" in /*) ;; *) echo "G0 STOP: OUT_PATH must be absolute"; exit 2;; esac; mkdir -p "$KO"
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
# IRF_MTIME (optional): the device's default initramfs was generated with the build
# machine's clock, not the banner time. Build usr/ first with that exact time (seconds),
# so its cpio and gzip bytes match; the banner time is used for everything else.
# usr/ is not rebuilt later: the time is not part of its command line (if_changed).
if [ -n "${IRF_MTIME:-}" ]; then
  case "$IRF_MTIME" in *[!0-9]*) echo "G0 STOP: IRF_MTIME must be seconds since 1970"; exit 2;; esac
  echo "== initramfs (usr/) with mtime $IRF_MTIME ($(date -u -d @$IRF_MTIME))"
  make ARCH=arm CROSS_COMPILE=$CROSS CC=${CROSS}gcc O=$KO LOCALVERSION= KBUILD_BUILD_USER=ntgrbuild KBUILD_BUILD_HOST=ntgrbc-fwbuild2 \
    KBUILD_BUILD_VERSION=1 KBUILD_BUILD_TIMESTAMP="@$IRF_MTIME" -j$(nproc) usr/ > $OUT/build-usr.log 2>&1 \
    || { tail -30 $OUT/build-usr.log; echo "G0 FAIL: usr/ did not build"; exit 3; }
  sha256sum $KO/usr/initramfs_data.cpio.gz | tee $OUT/initramfs.sha256
fi
echo "== build vmlinux"
# Qualcomm's scripts/gcc-wrapper.py turns warnings it does not know into errors ("error, forbidden warning").
# It only runs gcc and reads its messages, so calling gcc directly builds the same code.
grep -q 'gcc-wrapper' Makefile && echo "gcc-wrapper bypassed (CC=${CROSS}gcc)" | tee $OUT/cc-note.txt
make ARCH=arm CROSS_COMPILE=$CROSS CC=${CROSS}gcc O=$KO LOCALVERSION= KBUILD_BUILD_USER=ntgrbuild KBUILD_BUILD_HOST=ntgrbc-fwbuild2 \
  KBUILD_BUILD_VERSION=1 KBUILD_BUILD_TIMESTAMP='Fri Oct 12 12:15:16 PDT 2018' \
  -j$(nproc) vmlinux Image > $OUT/build.log 2>&1 || { echo "== first errors"; grep -n -m 20 -E "error:|error, forbidden|forbidden warning|Error [0-9]|No such file|not found|warnings being treated|\*\*\*" $OUT/build.log || true; tail -30 $OUT/build.log; echo "G0 FAIL: vmlinux did not build"; exit 3; }
cp $KO/System.map $OUT/System.map
cp $KO/arch/arm/boot/Image $OUT/Image
sha256sum $OUT/Image | tee $OUT/Image.sha256
# Path strings: how many __FILE__-style strings start with the source path, and their prefix length
echo "srctree=$KDIR (length ${#KDIR}); O=$KO (length ${#KO})" | tee $OUT/paths.txt
echo "strings starting with srctree: $(strings -a -n 8 $KO/vmlinux | grep -c "^$KDIR/" || true)" | tee -a $OUT/paths.txt
# no grep -m1 here: it would close the pipe early, and pipefail would stop the script
BANNER=$(strings $KO/vmlinux | grep '^Linux version' || true); echo "${BANNER%%$'\n'*}" | tee $OUT/banner.txt

echo "== G1 sources (paths kept) for the lab"
G1=""
for f in net/rmnet_data drivers/net/ethernet/msm/rmnet_data drivers/platform/msm/ipa/ipa_v3/ipa_dp.c drivers/platform/msm/ipa/ipa_v3/rmnet_ipa.c \
         drivers/platform/msm/ipa/ipa_v3/ipa_i.h include/linux/rmnet_data.h include/uapi/linux/rmnet_data.h net/core/dev.c \
         include/linux/netdevice.h include/linux/skbuff.h kernel/softirq.c include/linux/bottom_half.h include/linux/preempt.h kernel/ksysfs.c net/ipv4/tcp_offload.c net/ipv4/af_inet.c net/ipv4/ip_input.c net/core/skbuff.c; do
  if [ -e "$KDIR/$f" ]; then G1="$G1 $f"; else echo "not in tree: $f"; fi
done | tee $OUT/g1-missing.txt
for f in net/rmnet_data drivers/net/ethernet/msm/rmnet_data drivers/platform/msm/ipa/ipa_v3/ipa_dp.c drivers/platform/msm/ipa/ipa_v3/rmnet_ipa.c \
         drivers/platform/msm/ipa/ipa_v3/ipa_i.h include/linux/rmnet_data.h include/uapi/linux/rmnet_data.h net/core/dev.c \
         include/linux/netdevice.h include/linux/skbuff.h kernel/softirq.c include/linux/bottom_half.h include/linux/preempt.h kernel/ksysfs.c net/ipv4/tcp_offload.c net/ipv4/af_inet.c net/ipv4/ip_input.c net/core/skbuff.c; do
  [ -e "$KDIR/$f" ] && G1="$G1 $f" || true
done
tar -czf $OUT/g1-sources.tgz -C "$KDIR" $G1
tar -czf $OUT/g1-generated.tgz -C "$KO" .config include/generated arch/arm/include/generated
ls -l $OUT/g1-sources.tgz $OUT/g1-generated.tgz
# G3/G4: build xlite_gro.ko in this verified tree if the module source is in the repo root
XG=""
if [ -f /w/xlite_gro/xlite_gro.c ]; then XG=/w/xlite_gro
elif [ -f /w/xlite_gro.c ] && [ -f /w/xlite_gro_fp.h ] && [ -f /w/module.sh ]; then XG=/w   # files uploaded loose in the repo root
fi
if [ -n "$XG" ]; then
  echo "== xlite_gro module (G3 build + G4 static checks), source: $XG"
  rm -rf /work/xlite_gro_src && mkdir -p /work/xlite_gro_src
  cp "$XG/xlite_gro.c" "$XG/xlite_gro_fp.h" "$XG/module.sh" /work/xlite_gro_src/
  # Kbuild is written here, not copied: a loose root Kbuild may belong to something else
  printf 'obj-m := xlite_gro.o\nccflags-y := -Wall -Wextra\n' > /work/xlite_gro_src/Kbuild
  sha256sum /work/xlite_gro_src/xlite_gro.c /work/xlite_gro_src/xlite_gro_fp.h /work/xlite_gro_src/module.sh | tee $OUT/module-source.sha256
  bash /work/xlite_gro_src/module.sh "$KDIR" "$KO" "$CROSS" "$OUT" /w/g0/devinfo.txt 2>&1 | tee $OUT/module-g4.txt || echo "module step failed (see module-g4.txt)"
else
  echo "== xlite_gro module: SKIPPED, no xlite_gro/ folder in the repo root (/w); found: $(ls /w | tr '\n' ' ')" | tee $OUT/module-g4.txt
fi
echo "== compare"
python3 /w/g0/compare.py /w/g0/kallsyms.txt $KO/System.map | tee $OUT/G0-compare.md
exit ${PIPESTATUS[0]}
