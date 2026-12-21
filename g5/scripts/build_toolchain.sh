#!/bin/bash
# Runs inside ubuntu:18.04. Brief section 4 recipe, unchanged except: python3 added to apt
# (the ubuntu:18.04 image has no python3; the ubsan.c fix calls it).
set -euxo pipefail
export DEBIAN_FRONTEND=noninteractive
apt-get update -qq
apt-get install -y curl xz-utils bzip2 make bc gcc g++ libgmp-dev libmpfr-dev libmpc-dev perl python python3 cpio file ca-certificates
mkdir -p /work/src /work/tc && cd /work/src
curl -fLO https://ftp.gnu.org/gnu/binutils/binutils-2.25.tar.bz2
curl -fLO https://ftp.gnu.org/gnu/gcc/gcc-4.9.2/gcc-4.9.2.tar.bz2
tar xjf binutils-2.25.tar.bz2 && tar xjf gcc-4.9.2.tar.bz2
python3 -c "import sys;p=sys.argv[1];t=open(p).read();open(p,'w').write(t.replace(\"xloc.file == '\\\\0'\",\"xloc.file[0] == '\\\\0'\"))" gcc-4.9.2/gcc/ubsan.c
# Evidence: print every xloc.file comparison. The check is that the form gcc 7 rejects
# (pointer compared with a char, "xloc.file == '") is gone, whichever form 4.9.2 had.
grep -n "xloc.file" gcc-4.9.2/gcc/ubsan.c || true
if grep -q "xloc.file == '" gcc-4.9.2/gcc/ubsan.c; then echo "ubsan.c fix did not apply"; exit 1; fi
export CFLAGS="-O2 -fgnu89-inline" CXXFLAGS="-O2 -std=gnu++98 -fpermissive"
mkdir bb && cd bb && ../binutils-2.25/configure --target=arm-linux-gnueabi --prefix=/work/tc --disable-nls --disable-werror && make -j$(nproc) MAKEINFO=true && make install MAKEINFO=true
export PATH=/work/tc/bin:$PATH
cd /work/src && mkdir gb && cd gb && ../gcc-4.9.2/configure --target=arm-linux-gnueabi --prefix=/work/tc \
  --enable-languages=c --without-headers --disable-nls --disable-shared --disable-threads --disable-multilib \
  --disable-libssp --disable-libgomp --disable-libquadmath --disable-libatomic --disable-libitm --disable-libsanitizer --disable-werror \
  && make -j$(nproc) all-gcc MAKEINFO=true && make install-gcc MAKEINFO=true
/work/tc/bin/arm-linux-gnueabi-gcc --version | head -1 | grep -q ' 4\.9\.2'
