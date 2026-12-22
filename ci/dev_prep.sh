#!/bin/bash
# Runs once inside ubuntu:18.04 (repo at /w, toolchain at /work/tc), then its result is cached.
# Makes the device kernel tree ready for building one module, WITHOUT building the kernel:
# an external module needs headers, the config and the host tools (modules_prepare), nothing else.
# Same source path, O= path, config and make variables as build.sh (G0), so the .ko must be byte-identical
# to the one G0 builds; the full G0 run at the end proves that.
set -euo pipefail
: "${GPL_URL:?}" "${SRC_PATH:?}" "${OUT_PATH:?}"
CROSS=/work/tc/bin/arm-linux-gnueabi-
mkdir -p /work/gpl /work/nested "$(dirname "$SRC_PATH")" "$OUT_PATH" /w/cache
if [ -n "${KTREE:-}" ]; then cp -a "$KTREE" "$SRC_PATH"      # local test: a ready tree
else
  curl -fL --retry 3 -o /work/gpl.tgz "$GPL_URL"; sha256sum /work/gpl.tgz
  tar -xf /work/gpl.tgz -C /work/gpl && rm -f /work/gpl.tgz
  find /work/gpl -type f | grep -iE '(kernel|linux)[^/]*\.(tar\.gz|tgz|tar\.bz2|tar\.xz|tar)$' | while read -r a; do
    d="/work/nested/$(basename "$a")"; mkdir -p "$d"; tar -xf "$a" -C "$d" || true; done
  KDIR=""
  while read -r mk; do d=$(dirname "$mk")
    if grep -q '^VERSION = 3' "$mk" && grep -q '^PATCHLEVEL = 18' "$mk" && [ -d "$d/arch/arm" ]; then KDIR=$d; break; fi
  done < <(find /work/gpl /work/nested -name Makefile -print0 2>/dev/null | xargs -0 grep -l '^SUBLEVEL = 31' 2>/dev/null)
  [ -n "$KDIR" ] || { echo "FAIL: no 3.18.31 ARM tree in the archive"; exit 2; }
  mv "$KDIR" "$SRC_PATH"
fi
cd "$SRC_PATH"
make ARCH=arm mrproper >/dev/null
awk '/^== config/{f=1;next} /^== exported/{f=0} f' /w/devinfo.txt > "$OUT_PATH/.config"
MK="make -C $SRC_PATH ARCH=arm CROSS_COMPILE=$CROSS CC=${CROSS}gcc O=$OUT_PATH LOCALVERSION="
$MK olddefconfig >/dev/null
$MK modules_prepare > /work/prepare.log 2>&1 || { tail -30 /work/prepare.log; echo "FAIL: modules_prepare"; exit 3; }
[ "$(cat "$OUT_PATH/include/config/kernel.release")" = 3.18.31 ] || { echo "FAIL: release is $(cat "$OUT_PATH/include/config/kernel.release")"; exit 3; }
# Keep what a module build reads; drop the sources of the kernel itself
B=${SRC_PATH#/}
tar -czf /w/cache/devtree.tgz -C / --exclude="$B/.git" --exclude="$B/Documentation" --exclude="$B/firmware" \
  --exclude="$B/drivers/*.c" --exclude="$B/drivers/*.S" --exclude="$B/fs/*.c" --exclude="$B/sound/*.c" \
  --exclude="$B/arch/*/boot/dts" "$B" "${OUT_PATH#/}"
ls -l /w/cache/devtree.tgz; echo "DEV PREP: PASS"
