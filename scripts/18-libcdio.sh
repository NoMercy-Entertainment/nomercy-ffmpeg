#!/bin/bash

EXTRA_FLAGS=""

if [[ ${TARGET_OS} == "darwin" ]]; then
    EXTRA_FLAGS="--without-iconv"
fi

if [[ "${ARCH}" == "x86_64" && "${TARGET_OS}" == "linux" ]]; then
    cd /build/libcddb
    ./configure --prefix=${PREFIX} --enable-static --disable-shared --with-pic ${EXTRA_FLAGS} \
        --host=${CROSS_PREFIX%-} 2>&1 | log

    if [ ${PIPESTATUS[0]} -ne 0 ]; then
        exit 1
    fi

    make -j$(nproc) && make install || exit 1
    echo "Libs.private: -lstdc++" >>${PREFIX}/lib/pkgconfig/libcddb.pc
    rm -rf /build/libcddb
fi

# Only the headers, the libraries and the pkg-config files are built. A git
# checkout of 2.4.0 has no doc/version.texi (only a release tarball or a
# maintainer-mode build has one), so "make" stops in doc/, and maintainer mode
# (what autogen.sh configures with) needs help2man, which the build image does
# not have. The programs in src/ and the tests are not shipped.
cd /build/libcdio
autoreconf -fi 2>&1 | log
if [ ${PIPESTATUS[0]} -ne 0 ]; then
    exit 1
fi
./configure --prefix=${PREFIX} --enable-static --disable-shared --with-pic ${EXTRA_FLAGS} \
    --host=${CROSS_PREFIX%-} 2>&1 | log

if [ ${PIPESTATUS[0]} -ne 0 ]; then
    exit 1
fi

make -j$(nproc) -C include || exit 1
make -j$(nproc) -C lib || exit 1
make -C include install || exit 1
make -C lib install || exit 1
make install-pkgconfigDATA || exit 1
if [[ ! -f "${PREFIX}/lib/libcdio.a" || ! -f "${PREFIX}/lib/pkgconfig/libcdio.pc" || ! -f "${PREFIX}/include/cdio/version.h" ]]; then
    log "Error: libcdio did not install libcdio.a, libcdio.pc and cdio/version.h into ${PREFIX}"
    exit 1
fi
if [[ ${TARGET_OS} == "darwin" ]]; then
    echo "Libs.private: -lstdc++ -framework DiskArbitration -framework IOKit" >>${PREFIX}/lib/pkgconfig/libcdio.pc
else
    echo "Libs.private: -lstdc++" >>${PREFIX}/lib/pkgconfig/libcdio.pc
fi
rm -rf /build/libcdio

# libcdio-paranoia
cd /build/libcdio-paranoia
./autogen.sh --prefix=${PREFIX} --enable-static --disable-shared --with-pic ${EXTRA_FLAGS} \
    --host=${CROSS_PREFIX%-}
./configure --prefix=${PREFIX} --enable-static --disable-shared --with-pic ${EXTRA_FLAGS} \
    --host=${CROSS_PREFIX%-} 2>&1 | log

if [ ${PIPESTATUS[0]} -ne 0 ]; then
    exit 1
fi

make -j$(nproc) && make install || exit 1
if [[ ${TARGET_OS} == "darwin" ]]; then
    echo "Libs.private: -lstdc++ -framework DiskArbitration -framework IOKit" >>${PREFIX}/lib/pkgconfig/libcdio_paranoia.pc
else
    echo "Libs.private: -lstdc++" >>${PREFIX}/lib/pkgconfig/libcdio_paranoia.pc
fi
rm -rf /build/libcdio-paranoia

add_enable "--enable-libcdio"

exit 0
