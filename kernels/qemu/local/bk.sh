# bk.sh <srcdir> : like g5/scripts/build_kernel.sh, on this host (make 4.3, gcc 13 for the host tools)
set -e; cd $1; export PATH=/work/tc/bin:$PATH
MK="make KCFLAGS=-mword-relocations ARCH=arm CROSS_COMPILE=arm-linux-gnueabi- LOCALVERSION= KBUILD_BUILD_VERSION=1"
if [ ! -f .xg-config ]; then
sed -i 's/defined(CONFIG_SMP) && defined(CONFIG_ARM_PSCI)/defined(CONFIG_ARM_PSCI)/' arch/arm/include/asm/psci.h
sed -i 's/^YYLTYPE yylloc;/extern YYLTYPE yylloc;/' scripts/dtc/dtc-lexer.lex.c_shipped scripts/dtc/dtc-lexer.l
$MK multi_v7_defconfig >/dev/null
ARCH=arm CROSS_COMPILE=arm-linux-gnueabi- scripts/kconfig/merge_config.sh -m .config $S/q/g5/kernel/fragment.config $S/q/g5/kernel/extra.config /dev/stdin >/dev/null <<'C'
CONFIG_IKCONFIG=y
CONFIG_IKCONFIG_PROC=y
CONFIG_ZLIB_INFLATE=y
# CONFIG_KPROBES is not set
# CONFIG_JUMP_LABEL is not set
C
$MK olddefconfig >/dev/null; cp .config .xg-config; fi
$MK KBUILD_BUILD_TIMESTAMP="${2:-Mon Jan 1 00:00:00 UTC 2024}" -j4 zImage
