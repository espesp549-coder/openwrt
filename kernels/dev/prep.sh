#!/bin/bash
# In ubuntu:18.04. The 12.06.03.00 kernel tree with the device's configuration, ready for compiling single objects and
# modules (same paths, configuration and make variables as build.sh, G0). Result: /w/cache/fulltree.tgz
set -euo pipefail
cd /work; mkdir -p "$(dirname "$SRC_PATH")" "$OUT_PATH" /w/cache
cd /w && bash kernels/ci/tree.sh "$GPL_URL" /work/ref && mv /work/ref "$SRC_PATH"; cd "$SRC_PATH"
make ARCH=arm mrproper >/dev/null
awk '/^== config/{f=1;next} /^== exported/{f=0} f' /w/devinfo.txt > "$OUT_PATH/.config"
make ARCH=arm CROSS_COMPILE=$CROSS O=$OUT_PATH LOCALVERSION= olddefconfig >/dev/null
grep -rl --include='*.h' -E '^#define[[:space:]]+TRACE_INCLUDE_PATH[[:space:]]+\.[[:space:]]*$' drivers net 2>/dev/null | xargs -r -n1 dirname | sort -u | while read d; do [ -f "$d/Makefile" ] && printf '\n# xlite-g0 trace fix\nccflags-y += -I$(src)\n' >> "$d/Makefile"; done
make -C "$SRC_PATH" ARCH=arm CROSS_COMPILE=$CROSS CC=${CROSS}gcc O=$OUT_PATH LOCALVERSION= modules_prepare > /work/prepare.log 2>&1 || { tail -30 /work/prepare.log; exit 3; }
tar -czf /w/cache/fulltree.tgz -C / --exclude=Documentation --exclude='*/arch/*/boot/dts' --exclude='*/sound' --exclude='*/drivers/gpu' --exclude='*/drivers/staging' --exclude='*/firmware/*' "${SRC_PATH#/}" "${OUT_PATH#/}"
ls -l /w/cache/fulltree.tgz
