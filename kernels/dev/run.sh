#!/bin/bash
# run.sh prep|toolchain|<script in kernels/dev> args...: runs it in ubuntu:18.04 with the tree of the cache
set -euo pipefail
S=$1; shift; docker run --rm -v "$PWD:/w" -v "$PWD/tc:/work/tc" -e SRC_PATH -e OUT_PATH -e GPL_URL -e CROSS=/work/tc/bin/arm-linux-gnueabi- ubuntu:18.04 bash -c '
S=$1; shift; [ "$S" = toolchain ] && exec bash /w/g5/scripts/build_toolchain.sh
for i in 1 2 3 4 5; do apt-get update -qq && DEBIAN_FRONTEND=noninteractive apt-get install -y -qq curl ca-certificates xz-utils bzip2 make bc python3 python gcc libc6-dev file cpio perl p7zip-full >/dev/null 2>&1 && break; sleep 10; done
[ "$S" = prep ] || { tar -xzf /w/cache/fulltree.tgz -C /; C=$OUT_PATH/include; : > $C/config/auto.conf.cmd; sleep 1; touch $C/config/tristate.conf $C/config/auto.conf $C/generated/autoconf.h; } # the cached tree lacks sound, gpu, staging: Kconfig must not be read again
cd /w; exec bash kernels/dev/$S.sh "$@"' x "$S" "$@"
