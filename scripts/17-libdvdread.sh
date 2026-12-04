#!/bin/bash

# The three sources come from the organisation's sources mirror, each pinned
# by its SHA-256 (fetch-source, defined in ffmpeg-base.dockerfile).

#region libdvdcss
# 1.5.0 removed autotools; 1.6.0 builds with Meson only, as libdvdnav below.
fetch-source libdvdcss-1.6.0 34d6f8226e17744a198c4a9d0e47cac627228a0ab2c2fea8a9ef0d0c8d177320 /build/libdvdcss || exit 1
cd /build/libdvdcss

meson setup build --prefix=${PREFIX} --libdir=lib --buildtype=release \
    --default-library=static --wrap-mode=nodownload \
    -Denable_docs=false -Denable_examples=false \
    --cross-file="/build/cross_file.txt" 2>&1 | log
if [ ${PIPESTATUS[0]} -ne 0 ]; then
    exit 1
fi

ninja -j$(nproc) -C build && ninja -C build install || exit 1
dvdcss_pc=${PREFIX}/lib/pkgconfig/libdvdcss.pc
if [ ! -f "${dvdcss_pc}" ]; then
    log "libdvdcss: ${dvdcss_pc} was not installed"
    exit 1
fi
# One Libs.private field: pkg-config rejects a file that has two, and Meson
# writes one itself on darwin (CoreFoundation, IOKit).
if grep -q '^Libs.private:' "${dvdcss_pc}"; then
    sed -i 's|^Libs.private:.*|& -lstdc++|' "${dvdcss_pc}"
else
    echo "Libs.private: -lstdc++" >>"${dvdcss_pc}"
fi
rm -rf /build/libdvdcss && cd /build
#endregion

#region libdvdread
# 7.0.0 removed autotools; 7.1.1 builds with Meson only. FFmpeg 9.1 asks for
# dvdread >= 6.1.1, and libdvdnav 7.0.0 for >= 6.0.0.
fetch-source libdvdread-7.1.1 9f225be8e71dad49a6ddbadc8bc0cb1df97088880af129d0f1b665d4a9dafe16 /build/libdvdread || exit 1
cd /build/libdvdread

# --wrap-mode=nodownload: dvdcss must be the one built above.
meson setup build --prefix=${PREFIX} --libdir=lib --buildtype=release \
    --default-library=static --wrap-mode=nodownload \
    -Denable_docs=false -Dlibdvdcss=enabled \
    --cross-file="/build/cross_file.txt" 2>&1 | log
if [ ${PIPESTATUS[0]} -ne 0 ]; then
    exit 1
fi

ninja -j$(nproc) -C build && ninja -C build install || exit 1
if [ ! -f "${PREFIX}/lib/pkgconfig/dvdread.pc" ]; then
    log "libdvdread: ${PREFIX}/lib/pkgconfig/dvdread.pc was not installed"
    exit 1
fi
# Not the file pkg-config reads (that is dvdread.pc, which Meson wrote):
# scripts/58-dvdread-protocol.sh tests for this one by name.
echo "Libs.private: -ldvdnav -ldvdcss -lstdc++" >>${PREFIX}/lib/pkgconfig/libdvdread.pc
rm -rf /build/libdvdread && cd /build
#endregion

#region libdvdnav
# 7.0.0 fixes CVE-2026-112057 (an out-of-bounds read in
# dvdnav_describe_title_chapters, which FFmpeg's dvdvideo demuxer calls). It
# builds with Meson only: 7.0.0 removed autotools. Its API is 6.1.1's plus
# additions, and it takes libdvdread from 6.0.0 on.
fetch-source libdvdnav-7.0.0 e85119a448d53d121b82dbaae3c20677a196b766c65be3b2296b14fc17a75b6d /build/libdvdnav || exit 1
cd /build/libdvdnav

# --wrap-mode=nodownload: dvdread must be the one built above, never a
# subproject meson fetches on its own.
meson setup build --prefix=${PREFIX} --libdir=lib --buildtype=release \
    --default-library=static --wrap-mode=nodownload \
    -Denable_docs=false -Denable_examples=false \
    --cross-file="/build/cross_file.txt" 2>&1 | log
if [ ${PIPESTATUS[0]} -ne 0 ]; then
    exit 1
fi

ninja -j$(nproc) -C build && ninja -C build install || exit 1
# Meson writes dvdnav.pc with dvdread under Requires.private. The static
# link also needs what dvdread's own .pc line above adds, and the threads
# library on platforms that have one: say so in the file pkg-config reads.
# (Up to 6.1.1 this line went to a libdvdnav.pc nobody reads; the autotools
# build installed dvdnav.pc too.)
dvdnav_pc=${PREFIX}/lib/pkgconfig/dvdnav.pc
if [ ! -f "${dvdnav_pc}" ]; then
    log "libdvdnav: ${dvdnav_pc} was not installed"
    exit 1
fi
# One Libs.private field: pkg-config rejects a file that has two.
if grep -q '^Libs.private:' "${dvdnav_pc}"; then
    sed -i 's|^Libs.private:.*|& -ldvdread -ldvdcss -lstdc++|' "${dvdnav_pc}"
else
    echo "Libs.private: -ldvdread -ldvdcss -lstdc++" >>"${dvdnav_pc}"
fi
if ! ${PKG_CONFIG:-pkg-config} --exists --static dvdnav; then
    log "libdvdnav: pkg-config cannot read ${dvdnav_pc}:"
    log "$(${PKG_CONFIG:-pkg-config} --static --libs dvdnav 2>&1)"
    exit 1
fi
rm -rf /build/libdvdnav && cd /build
#endregion

add_enable "--enable-libdvdread --enable-libdvdnav"
add_extralib "-ldvdcss"

if [ -f /build/ffmpeg/libavformat/dvdvideodec.c ]; then
    # patch ffmpeg to use libdvdcss
    apply_sed "#include <dvdread\/nav_read.h>" "a #include <dvdcss\/dvdcss.h>" "/build/ffmpeg/libavformat/dvdvideodec.c"
fi

exit 0
