cd $S
# same code at other addresses, another build date
bash variant.sh moved "sed -i 's/^# CONFIG_CRYPTO_TWOFISH is not set/CONFIG_CRYPTO_TWOFISH=y/;s/^# CONFIG_IFB is not set/CONFIG_IFB=y/;s/^# CONFIG_REISERFS_FS is not set/CONFIG_REISERFS_FS=y/' .config; printf '\nint xg_shift_fn(int a){return a*7+3;}\nchar xg_shift[12345]={1};\n' >> init/version.c" 'Tue Mar 5 10:11:12 UTC 2024'
# one field of net_device moved: hard_header_len
bash variant.sh field "sed -i 's/^\tunsigned short\t\thard_header_len;/\tunsigned short\t\txg_pad;/; s/^\tstruct phy_device \*phydev;/\tstruct phy_device *phydev; unsigned short hard_header_len;/' include/linux/netdevice.h; grep -c 'phydev; unsigned short hard_header_len' include/linux/netdevice.h"
bash variant.sh missing "sed -i 's/\bdev_gro_receive\b/dev_gro_receive2/' net/core/dev.c"
bash variant.sh option "sed -i 's/^# CONFIG_BSD_PROCESS_ACCT is not set/CONFIG_BSD_PROCESS_ACCT=y/' .config"
bash variant.sh timerstats "sed -i 's/^# CONFIG_TIMER_STATS is not set/CONFIG_TIMER_STATS=y/' .config"
# one constant in one checked function
bash variant.sh insn "sed -i 's/^#define MAX_GRO_SKBS 8/#define MAX_GRO_SKBS 9/' net/core/dev.c; grep -c 'MAX_GRO_SKBS 9' net/core/dev.c"
