LIMIT=${3:-200} bash $S/k/kernels/qemu/run.sh $S/zn-$1 $S/m0/xlite_gro.ko $2 $S/bb/x/bin/busybox $S/net > $S/qt-$1.log; echo "== $1 $2"; grep -a "KERNEL\|xlite\|RESULT\|load\|panic" $S/qt-$1.log
