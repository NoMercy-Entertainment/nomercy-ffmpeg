#!/bin/bash

cd /build/lame
# No autoreconf: LAME 4.0's configure.ac asks for autoconf 2.73 and Ubuntu
# 24.04 has 2.71. The release tarball ships its own configure.

if [[ ${ARCH} == "arm64" && ${TARGET_OS} == "darwin" ]]; then
    CROSS_PREFIX=aarch64-apple-darwin-
fi

./configure --prefix=${PREFIX} --enable-static --disable-shared --enable-nasm --disable-gtktest --disable-cpml --disable-frontend --disable-decoder \
    --host=${CROSS_PREFIX%-} 2>&1 | log

if [ ${PIPESTATUS[0]} -ne 0 ]; then
    exit 1
fi

make -j$(nproc) && make install || exit 1
rm -rf /build/lame

add_enable "--enable-libmp3lame"

exit 0
