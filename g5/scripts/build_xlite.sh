#!/bin/bash
# Runs inside ubuntu:18.04 (repo at /w, toolchain at /work/tc, built tree at /w/linux).
# G5 phase 2, brief section 6: build xlite_gro.ko for the TEST kernel with a fingerprint table from
# gen_fp.py, plus the corrupt variants for test 10a, each in its own folder under /w/out/xlite/.
# xlite_gro.c is copied unchanged; nothing is loaded here.
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive
[ -n "${NO_APT:-}" ] || { for i in 1 2 3 4 5; do apt-get update -qq && apt-get install -y -qq make gcc perl binutils python3 >/dev/null && break; echo "apt retry $i"; sleep 15; done; }
CROSS=/work/tc/bin/arm-linux-gnueabi-
SRC=${XG_SRC:-/w/xlite_gro}; MAP=/w/out/kernel/System.map; OUT=${XG_OUT:-/w/out/xlite}
VER=$(sed -n 's/.*UTS_VERSION "\(.*\)"/\1/p' /w/out/kernel/uts_version.txt)
[ -n "$VER" ] || { echo "FAIL: no UTS_VERSION in out/kernel/uts_version.txt"; exit 1; }
echo "test kernel: release 3.18.31, uname -v [$VER]"
rm -rf "$OUT"; mkdir -p "$OUT"
KC=; [ ! -d "$SRC/kcheck" ] || KC=1      # the r8 baseline still has the old address table
echo "source sha256:"; (cd "$SRC" && sha256sum xlite_gro.c Kbuild) | tee "$OUT/source.sha256"

MK="make -s -C /w/linux ARCH=arm CROSS_COMPILE=$CROSS LOCALVERSION="
build() { # build <name> <old table: gen_fp args... | kernel check: sed expression for the table>
  local n=$1; shift; local B=$OUT/$n
  mkdir -p "$B"; cp "$SRC/xlite_gro.c" "$SRC/Kbuild" "$B/"
  if [ -n "$KC" ]; then
    cp "$SRC/xlite_gro_kcheck.h" "$B/"
    if [ "$n" = good ]; then KC_EXTRA_FUNCS=page_address bash "$SRC/kcheck/table.sh" /w/out/kernel/Image "$B" $CROSS $MK M="$B" modules
    else sed "$1" "$OUT/good/xlite_gro_kc.h" > "$B/xlite_gro_kc.h"; ! cmp -s "$OUT/good/xlite_gro_kc.h" "$B/xlite_gro_kc.h" || { echo "FAIL: $n is not different"; exit 1; }; fi
  else python3 -I "$SRC/gen_fp.py" "$MAP" 3.18.31 "$@" "$B/xlite_gro_fp_qemu.h"; fi
  $MK M="$B" XG_FP=xlite_gro_fp_qemu.h modules > "$B/build.log" 2>&1 \
    || { cat "$B/build.log"; echo "FAIL: build $n"; exit 1; }
  grep -E "xlite_gro[a-z_]*\.[ch]:[0-9]+:[0-9]+: warning:" "$B/build.log" > "$B/warnings.txt" || true
  local vm; vm=$(strings -a "$B/xlite_gro.ko" | sed -n 's/^vermagic=//p')
  printf '%-26s sha256=%s vermagic=[%s] warnings=%s\n' "$n" "$(sha256sum "$B/xlite_gro.ko" | cut -d' ' -f1)" "$vm" "$(wc -l < "$B/warnings.txt")" | tee -a "$OUT/builds.txt"
  [ "$(echo "$vm" | sed 's/ *$//')" = "3.18.31 preempt mod_unload ARMv7 p2v8" ] || { echo "FAIL: vermagic $n"; exit 1; }
  ${CROSS}nm "$B/xlite_gro.ko" | grep -qE " (cleanup_module|__exitcall)" && { echo "FAIL: exit function in $n"; exit 1; } || true
}
if [ -n "$KC" ]; then
  build good
  hash_of() { # line of the hash of function $1 in the table
    local i l; i=$(grep -o '^\s"[^"\\]*' "$OUT/good/xlite_gro_kc.h" | tr -d '\t"' | grep -nxF "$1" | cut -d: -f1); l=$(grep -n '^static const u32 xg_kc_hash' "$OUT/good/xlite_gro_kc.h" | cut -d: -f1); echo $((l + i)); }
  bad() { echo "$1s/{ 0x[0-9a-e]/{ 0xf/;t;$1s/{ 0xf/{ 0xe/"; }      # another first digit in the hash on that line
  build corrupt_ip_rcv           "$(bad "$(hash_of ip_rcv)")"
  build corrupt_napi_gro_receive "$(bad "$(hash_of napi_gro_receive)")"
  build wrong_config             's/\(XG_KC_CONFIG 0x\)[0-9a-e]/\1f/;t;s/\(XG_KC_CONFIG 0x\)f/\1e/'
  build wrong_release            's/^#define XG_KC_RELEASE .*/#define XG_KC_RELEASE "3.18.32"/'
  build other_version            's/^#define XG_KC_VERSION .*/#define XG_KC_VERSION "#9 PREEMPT Thu Jan 1 00:00:00 UTC 1970"/'   # this one has to load
  V="corrupt_ip_rcv corrupt_napi_gro_receive wrong_config wrong_release other_version"; H=xlite_gro_kc.h
else
  build good                     "$VER"
  build corrupt_ip_rcv           "$VER" --corrupt ip_rcv
  build corrupt_napi_gro_receive "$VER" --corrupt napi_gro_receive
  build wrong_version            "#9 PREEMPT Thu Jan 1 00:00:00 UTC 1970"
  V="corrupt_ip_rcv corrupt_napi_gro_receive wrong_version"; H=xlite_gro_fp_qemu.h
fi
# evidence that each variant differs from good only where intended
for n in $V; do echo "== $n vs good (table diff)"; diff "$OUT/good/$H" "$OUT/$n/$H" || true; done | tee "$OUT/variants.diff"
${CROSS}nm -u "$OUT/good/xlite_gro.ko" | awk '{print $2}' > "$OUT/good/nm-u.txt"
echo "undefined symbols in good: $(wc -l < "$OUT/good/nm-u.txt")"
echo "BUILD XLITE: PASS"
