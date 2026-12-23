#!/bin/bash
# table.sh <Image[.gz]> <module dir> <CROSS prefix> <make command...>: writes <module dir>/xlite_gro_kc.h for that kernel.
# Builds the module once with a stand-in table, to see what it calls and which options its headers mention.
# KC_EXTRA_FUNCS: more function names, for a test kernel that needs them (the device build has none).
# Leaves options.txt, called.txt and the work files of gen_kc.py in <module dir>/kcgen/.
set -euo pipefail
IMG=$1; M=$2; CROSS=$3; shift 3; K=$(cd "$(dirname "$0")" && pwd); W=$M/kcgen; rm -rf "$W"; mkdir -p "$W"
{ cat "$K/funcs.txt"; printf '%s\n' ${KC_EXTRA_FUNCS:-}; } | grep . > "$W/funcs.txt"
gen() { python3 -I "$K/gen_kc.py" "$IMG" "$W/funcs.txt" "$W/options.txt" "$W/called.txt" "$M/xlite_gro_kc.h" 0x81 "$W"; }
echo CONFIG_PREEMPT > "$W/options.txt"; echo napi_gro_receive > "$W/called.txt"; gen > "$W/log1.txt"
"$@" > "$W/build.log" 2>&1 || { grep -nE 'error|Error' "$W/build.log" | head -20; echo "FAIL: build with the stand-in table"; exit 5; }
tr ' ' '\n' < "$M/.xlite_gro.o.cmd" | sed -n 's#^include/config/\(.*\)\.h)*$#\1#p' | tr 'a-z/' 'A-Z_' | sed 's/^/CONFIG_/' | LC_ALL=C sort -u > "$W/options.txt"
"${CROSS}nm" -u "$M/xlite_gro.ko" | awk '{print $2}' | grep -vE '^(jiffies|init_uts_ns|init_net|kmalloc_caches|contig_page_data|mem_map|__pv_phys_pfn_offset|__pv_offset|__stack_chk_guard|__stack_chk_fail|param_ops_int|param_ops_ulong|param_ops_charp|__this_module|__aeabi_unwind_cpp_pr[01])$' | LC_ALL=C sort -u > "$W/called.txt"
echo "options mentioned by the headers: $(wc -l < "$W/options.txt"), functions called: $(wc -l < "$W/called.txt")"
N=$(grep -vxFf "$W/funcs.txt" "$W/called.txt" || true); [ -z "$N" ] || { echo "FAIL: called but not in funcs.txt:" $N; exit 6; }
gen
