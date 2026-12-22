#!/bin/bash
# Packs the built QEMU test kernel (/w/linux, /w/out/kernel) for the cache: only what module builds and QEMU need.
set -euo pipefail
cd /w; mkdir -p cache
[ -s linux/Module.symvers ] && [ -s out/kernel/zImage ] || { echo "FAIL: test kernel is not built"; exit 1; }
tar -czf cache/testkernel.tgz --exclude=linux/.git --exclude=linux/Documentation --exclude=linux/firmware --exclude='linux/vmlinux*' --exclude='linux/.tmp*' \
  --exclude='linux/drivers/*.[coS]' --exclude='linux/fs/*.[coS]' --exclude='linux/sound/*.[coS]' --exclude='linux/net/*.[coS]' \
  --exclude='linux/arch/*/boot' --exclude='linux/*.ko' --exclude='linux/*/built-in.o' --exclude='linux/*.a' \
  --exclude=out/kernel/vmlinux linux out/kernel
ls -l cache/testkernel.tgz; echo "PACK TEST KERNEL: PASS"
