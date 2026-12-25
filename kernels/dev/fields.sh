#!/bin/bash
# fields.sh <part/parts> <out.md>: see kernels/kcheck/fields.py. In ubuntu:18.04.
set -euo pipefail
export OBJDUMP=${CROSS}objdump OBJS="net/core/dev.o net/core/skbuff.o net/core/rtnetlink.o net/core/net-sysfs.o net/ipv4/tcp_offload.o net/ipv4/af_inet.o net/ipv4/ip_input.o net/netfilter/core.o net/ethernet/eth.o net/rmnet_data/ kernel/softirq.o kernel/notifier.o kernel/time/timer.o kernel/time/hrtimer.o drivers/platform/msm/ipa/ipa_v3/ipa_dp.o"
OBJS="${OBJS/net\/rmnet_data\//net/rmnet_data/rmnet_data_handlers.o net/rmnet_data/rmnet_map_data.o net/rmnet_data/rmnet_data_vnd.o net/rmnet_data/rmnet_data_config.o}"
python3 -I /w/kernels/kcheck/fields.py "$SRC_PATH" "$OUT_PATH" /w/kernels/kcheck/funcs.txt "$2" "$1" -- make -s -C "$SRC_PATH" ARCH=arm CROSS_COMPILE=$CROSS CC=${CROSS}gcc O=$OUT_PATH LOCALVERSION= -j$(nproc)
