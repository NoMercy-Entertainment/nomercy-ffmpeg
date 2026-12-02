#!/bin/bash

# There used to be a windows/aarch64 skip here, justified as "fribidi is not
# supported on Windows ARM64 it wants to use libdrm". fribidi has no libdrm
# dependency; the real failure was the aarch64-w64-mingw32 GCC crashing on
# -fstack-protector-strong (see ffmpeg-windows-aarch64.dockerfile). With that
# flag dropped fribidi cross-compiles normally, and libass needs it -- skipping
# it only moved the failure to "checking for fribidi >= 0.19.1... no".

# Only the library is built: gen.tab (the table generators), lib, and the
# pkg-config file. fribidi's autotools build has no switch to leave out bin/,
# doc/ and test/ (--disable-bin, --disable-docs and --disable-tests are Meson
# names that configure reports as unrecognised), and from 1.0.17 on bin/ makes
# its man page with help2man, which the build image does not have.
cd /build/fribidi
./autogen.sh --prefix=${PREFIX} --enable-static --disable-shared \
    --host=${CROSS_PREFIX%-} 2>&1 | log
if [ ${PIPESTATUS[0]} -ne 0 ]; then
    exit 1
fi

make -j$(nproc) -C gen.tab || exit 1
make -j$(nproc) -C lib || exit 1
make -C lib install || exit 1
make install-pkgconfigDATA || exit 1

if [[ ! -f "${PREFIX}/lib/libfribidi.a" || ! -f "${PREFIX}/lib/pkgconfig/fribidi.pc" ]]; then
    log "Error: fribidi did not install libfribidi.a and fribidi.pc into ${PREFIX}"
    exit 1
fi

rm -rf /build/fribidi

add_enable "--enable-libfribidi"

exit 0
