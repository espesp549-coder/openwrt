#!/bin/sh
# PID 1 in the guest (kernel cmdline init=/opt/g5/init.sh). No systemd: see README.
mount -t proc proc /proc
mount -t sysfs sysfs /sys
mount -t devtmpfs devtmpfs /dev 2>/dev/null
mkdir -p /dev/pts /dev/shm; mount -t devpts devpts /dev/pts; mount -t tmpfs tmpfs /dev/shm
mount -t tmpfs tmpfs /run; mount -t tmpfs tmpfs /tmp
mount -t debugfs debugfs /sys/kernel/debug 2>/dev/null
mount -o remount,rw /
hostname g5
ip link set lo up
export PATH=/usr/sbin:/usr/bin:/sbin:/bin HOME=/root
# phase 2 boots carry g5group=<group> on the kernel cmdline
if grep -q "g5group=" /proc/cmdline; then /opt/g5/run_p2.sh > /dev/console 2>&1; else /opt/g5/run.sh > /dev/console 2>&1; fi
sync; sync
poweroff -f 2>/dev/null; busybox poweroff -f 2>/dev/null; echo o > /proc/sysrq-trigger; reboot -f
