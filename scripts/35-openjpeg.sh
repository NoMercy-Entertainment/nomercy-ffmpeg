#!/bin/bash

#region libjpeg
cd /build/jpeg

# Configure and compile
./configure --disable-shared --enable-static \
    --host=${CROSS_PREFIX%-} 2>&1 | log

if [ ${PIPESTATUS[0]} -ne 0 ]; then
    log "Failed to build libjpeg"
    exit 1
fi

make && make install || exit 1

if [[ ${TARGET_OS} != "linux" ]]; then
    sed -i 's/^Libs: \(.*\)[\r|\n]/Libs: \1 -lz/' ${PREFIX}/lib/pkgconfig/libjpeg.pc
fi
echo "Libs.private: -lstdc++" >>${PREFIX}/lib/pkgconfig/libjpeg.pc

rm -rf /build/jpeg-v9f
cd /build
#endregion

#region libjpeg-turbo
cd /build/libjpeg-turbo
mkdir build && cd build
# darwin's CMAKE_COMMON_ARG has no CMAKE_SYSTEM_PROCESSOR, and
# libjpeg-turbo needs it to pick its SIMD code: line 99 of its CMakeLists
# lowercases it, and with it empty configure stops on "string no output
# variable specified". That has happened on every darwin build. Until the
# October 2026 audit the failure was silent, so libjpeg-turbo was never
# installed there and darwin linked the IJG libjpeg 9f built above instead
# (v1.0.44 darwin-x86_64 carries the IJG copyright; linux carries
# libjpeg-turbo 3.1.0). Linux sets the processor in CMAKE_COMMON_ARG already.
LIBJPEG_TURBO_EXTRA=""
if [[ ${TARGET_OS} == "darwin" ]]; then
    LIBJPEG_TURBO_EXTRA="-DCMAKE_SYSTEM_PROCESSOR=${ARCH}"
fi
cmake -S .. -B . \
    ${CMAKE_COMMON_ARG} ${LIBJPEG_TURBO_EXTRA}
make -j$(nproc) && make install || exit 1
if [[ ${TARGET_OS} != "linux" ]]; then
    sed -i 's/^Libs: \(.*\)[\r|\n]/Libs: \1 -lz/' ${PREFIX}/lib/pkgconfig/libjpeg.pc
fi
echo "Libs.private: -lstdc++" >>${PREFIX}/lib/pkgconfig/libjpeg.pc
cd /build
rm -rf /build/libjpeg-turbo
#endregion

#region openjpeg
cd /build/openjpeg
# CVE-2026-6192: the fix is on openjpeg's master and in no release (2.5.4 is
# the newest tag). The patch must apply, and the fix must be in the tree
# afterwards.
git apply /scripts/includes/openjpeg-pi-encode-overflow.patch || { log "Error: openjpeg-pi-encode-overflow.patch does not apply to openjpeg"; exit 1; }
if [[ $(grep -c 'l_step_l <= UINT_MAX / l_tcp->numlayers' src/lib/openjp2/pi.c) -ne 1 ]]; then
    log "Error: the overflow check (CVE-2026-6192) is not in openjpeg src/lib/openjp2/pi.c after applying the patch"
    exit 1
fi
# An out-of-bounds write in the decoder (opj_j2k_read_sod, upstream issue
# 1620; no CVE id): the fix is on openjpeg's master since 2026-02-10 and in no
# release. Same rule.
git apply /scripts/includes/openjpeg-read-sod-tile-part-index.patch || { log "Error: openjpeg-read-sod-tile-part-index.patch does not apply to openjpeg"; exit 1; }
if [[ $(grep -c 'l_current_tile_part <$' src/lib/openjp2/j2k.c) -ne 1 ]]; then
    log "Error: the tile-part index check is not in openjpeg src/lib/openjp2/j2k.c after applying the patch"
    exit 1
fi
mkdir build && cd build
cmake -S .. -B . \
    ${CMAKE_COMMON_ARG} \
    -DBUILD_PKGCONFIG_FILES=ON \
    -DBUILD_CODEC=OFF \
    -DWITH_ASTYLE=OFF \
    -DBUILD_TESTING=OFF 2>&1 | log

if [ ${PIPESTATUS[0]} -ne 0 ]; then
    log "Failed to build openjpeg"
    exit 1
fi

# Checked through PIPESTATUS, not `| log -a || exit`. Without pipefail -- and
# nothing here sets it -- a pipeline's status is its LAST command, which is
# log, which is tee, which succeeds. So `make | log -a || { ...; exit 1; }`
# looked guarded and could never fire: a failed build was logged and then
# carried on. PIPESTATUS[0] is the build's own status.
make -j$(nproc) 2>&1 | log -a
if [ ${PIPESTATUS[0]} -ne 0 ]; then
    log -a "openjpeg build failed"
    exit 1
fi
make install 2>&1 | log -a
if [ ${PIPESTATUS[0]} -ne 0 ]; then
    log -a "openjpeg install failed"
    exit 1
fi

OPENJPEG_PC="${PREFIX}/lib/pkgconfig/libopenjp2.pc"

if [ ! -f "${OPENJPEG_PC}" ]; then
    log "openjpeg install failed — libopenjp2.pc not found under ${PREFIX}"
    exit 1
fi

if [[ ${TARGET_OS} != "linux" ]]; then
    if grep -q "^Libs.private:" "${OPENJPEG_PC}"; then
        sed -i 's/^Libs.private:.*/Libs.private: -lstdc++ -lm -lpthread -lz/' "${OPENJPEG_PC}"
    else
        echo "Libs.private: -lstdc++ -lm -lpthread -lz" >>"${OPENJPEG_PC}"
    fi
fi

rm -rf /build/openjpeg
#endregion

add_enable "--enable-libopenjpeg"

exit 0
