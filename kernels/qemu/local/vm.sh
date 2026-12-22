# vm.sh <linux tree> <source.c> <image for the table> <outdir>: module for a vanilla test kernel, table from <image>
set -e; L=$1; SRC=$2; IMG=$3; O=$4; K=$S/k/kernels/kcheck; export PATH=/work/tc/bin:$PATH; rm -rf $O; mkdir -p $O/g; cp $SRC $O/xlite_gro.c; cp $K/xlite_gro_kcheck.h $O/; python3 -I $K/apply_kcheck.py $O/xlite_gro.c
printf 'obj-m := xlite_gro.o\nccflags-y := -Wall -Wextra -DXG_KC_FILE=\\"xlite_gro_kc.h\\"\n' > $O/Kbuild
MK="make -s -C $L ARCH=arm CROSS_COMPILE=arm-linux-gnueabi- LOCALVERSION= M=$O modules"; G="python3 -I $K/gen_kc.py $IMG $K/funcs.txt"
echo CONFIG_PREEMPT > $O/opt; echo napi_gro_receive > $O/called; $G $O/opt $O/called $O/xlite_gro_kc.h 0x81 $O/g > $O/gen.log; $MK > $O/build.log 2>&1 || { grep error $O/build.log; exit 1; }
tr ' ' '\n' < $O/.xlite_gro.o.cmd | sed -n 's#^include/config/\(.*\)\.h)*$#\1#p' | tr 'a-z/' 'A-Z_' | sed 's/^/CONFIG_/' | sort -u > $O/opt
arm-linux-gnueabi-nm -u $O/xlite_gro.ko | awk '{print $2}' | sort -u | grep -vE '^(jiffies|init_uts_ns|init_net|kmalloc_caches|contig_page_data|mem_map|__pv_.*|__stack_chk_.*|param_ops_.*|__this_module|__aeabi_unwind.*)$' > $O/called
$G $O/opt $O/called $O/xlite_gro_kc.h 0x81 $O/g >> $O/gen.log; $MK > $O/build.log 2>&1; cat $O/gen.log | tail -1; grep xlite_gro.*warning $O/build.log || true; wc -l < $O/opt; ls -l $O/xlite_gro.ko
