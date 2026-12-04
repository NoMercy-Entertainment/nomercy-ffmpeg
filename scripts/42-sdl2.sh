#!/bin/bash

CONFIG_ARG="-DSDL_SHARED=OFF \
            -DSDL_STATIC=ON \
            -DSDL_STATIC_PIC=ON \
            -DSDL_PULSEAUDIO=OFF \
            -DSDL_PULSEAUDIO_SHARED=OFF"

if [[ ${TARGET_OS} == "linux" && ${ARCH} == "x86_64" ]]; then
    # xxf86vm
    fetch-source libxxf86vm-1.1.7 7d7981ee5a03e67930741f7d7b643cc68ead8d10d41202a61afb3e48d150426d /build/libxxf86vm || exit 1
    cd /build/libxxf86vm
    ./autogen.sh --prefix=${PREFIX} --enable-static --disable-shared --with-pic \
        --host=${CROSS_PREFIX%-} ${EXTRA_FLAGS}
    ./configure --prefix=${PREFIX} --enable-static --disable-shared --with-pic \
        --host=${CROSS_PREFIX%-} ${EXTRA_FLAGS} 2>&1 | log

    if [ ${PIPESTATUS[0]} -ne 0 ]; then
        exit 1
    fi
    make -j$(nproc) && make install || exit 1
    rm -rf /build/libxxf86vm && cd /build

    # xrender
    fetch-source libxrender-0.9.13 b8837215eae1646da15c656e0416d6a151018ad85e6fc66483aca10a5b57ac51 /build/libxrender || exit 1
    cd /build/libxrender
    ./autogen.sh --prefix=${PREFIX} --enable-static --disable-shared --with-pic \
        --host=${CROSS_PREFIX%-} ${EXTRA_FLAGS}
    ./configure --prefix=${PREFIX} --enable-static --disable-shared --with-pic \
        --host=${CROSS_PREFIX%-} ${EXTRA_FLAGS} 2>&1 | log

    if [ ${PIPESTATUS[0]} -ne 0 ]; then
        exit 1
    fi
    make -j$(nproc) && make install || exit 1
    rm -rf /build/libxrender && cd /build

    # xscrnsaver
    fetch-source libxscrnsaver-1.2.5 c561f9747bd3b2c89ec52696320723e07c508362d71e482ce88f105f0b32a8c0 /build/libxscrnsaver || exit 1
    cd /build/libxscrnsaver
    ./autogen.sh --prefix=${PREFIX} --enable-static --disable-shared --with-pic \
        --host=${CROSS_PREFIX%-} ${EXTRA_FLAGS}
    ./configure --prefix=${PREFIX} --enable-static --disable-shared --with-pic \
        --host=${CROSS_PREFIX%-} ${EXTRA_FLAGS} 2>&1 | log

    if [ ${PIPESTATUS[0]} -ne 0 ]; then
        exit 1
    fi
    make -j$(nproc) && make install || exit 1
    rm -rf /build/libxscrnsaver && cd /build

    # xrandr
    fetch-source libxrandr-1.5.5 7f05ffecb8a8d6c2953bf796a87ef828c362b144ea97117f904e4546de081112 /build/libxrandr || exit 1
    cd /build/libxrandr
    ./autogen.sh --prefix=${PREFIX} --enable-static --disable-shared --with-pic \
        --host=${CROSS_PREFIX%-} ${EXTRA_FLAGS}
    ./configure --prefix=${PREFIX} --enable-static --disable-shared --with-pic \
        --host=${CROSS_PREFIX%-} ${EXTRA_FLAGS} 2>&1 | log

    if [ ${PIPESTATUS[0]} -ne 0 ]; then
        exit 1
    fi
    make -j$(nproc) && make install || exit 1
    rm -rf /build/libxrandr && cd /build

    # xi
    fetch-source libxi-1.8.4 a7d962c17a6b063b23c619ee9cf227538c85209e72ce64ae0b8d5e0f597649b0 /build/libxi || exit 1
    cd /build/libxi
    ./autogen.sh --prefix=${PREFIX} --enable-static --disable-shared --with-pic \
        --host=${CROSS_PREFIX%-} ${EXTRA_FLAGS}
    ./configure --prefix=${PREFIX} --enable-static --disable-shared --with-pic \
        --host=${CROSS_PREFIX%-} ${EXTRA_FLAGS} 2>&1 | log

    if [ ${PIPESTATUS[0]} -ne 0 ]; then
        exit 1
    fi
    make -j$(nproc) && make install || exit 1
    rm -rf /build/libxi && cd /build

    # xinerama
    fetch-source libxinerama-1.1.6 0c36a766f28590aa341e3641239d8598f465f6fd7df77d6459546b11b1c48eb3 /build/libxinerama || exit 1
    cd /build/libxinerama
    ./autogen.sh --prefix=${PREFIX} --enable-static --disable-shared --with-pic \
        --host=${CROSS_PREFIX%-} ${EXTRA_FLAGS}
    ./configure --prefix=${PREFIX} --enable-static --disable-shared --with-pic \
        --host=${CROSS_PREFIX%-} ${EXTRA_FLAGS} 2>&1 | log

    if [ ${PIPESTATUS[0]} -ne 0 ]; then
        exit 1
    fi
    make -j$(nproc) && make install || exit 1
    rm -rf /build/libxinerama && cd /build

    # xcursor
    fetch-source libxcursor-1.2.3 d05a0445892200b892edf3f0e578518270e6551e531d50960e61c186868825a1 /build/libxcursor || exit 1
    cd /build/libxcursor
    ./autogen.sh --prefix=${PREFIX} --enable-static --disable-shared --with-pic \
        --host=${CROSS_PREFIX%-} ${EXTRA_FLAGS}
    ./configure --prefix=${PREFIX} --enable-static --disable-shared --with-pic \
        --host=${CROSS_PREFIX%-} ${EXTRA_FLAGS} 2>&1 | log

    if [ ${PIPESTATUS[0]} -ne 0 ]; then
        exit 1
    fi
    make -j$(nproc) && make install || exit 1
    rm -rf /build/libxcursor && cd /build

    # libsamplerate
    fetch-source libsamplerate-0.2.2 8c6d71614621351704f2a7bf6419f800de6fe3575d1e8ff5ea1cbf7faf745f8d /build/libsamplerate || exit 1
    mkdir -p /build/libsamplerate/build && cd /build/libsamplerate/build
    cmake -S .. -B . \
        ${CMAKE_COMMON_ARG} \
        -DBUILD_TESTING=OFF -DLIBSAMPLERATE_EXAMPLES=OFF -DLIBSAMPLERATE_INSTALL=ON 2>&1 | log

    if [ ${PIPESTATUS[0]} -ne 0 ]; then
        exit 1
    fi
    make -j$(nproc) && make install || exit 1
    rm -rf /build/libsamplerate && cd /build

    # libpulse
    fetch-source pulseaudio-17.0 0aa8d832af591053c607b6cb8a24d70dd2eaf1f19a670927770b466250b42632 /build/pulseaudio || exit 1
    cd /build/pulseaudio
    echo >src/utils/meson.build
    echo >src/pulsecore/sndfile-util.c
    echo >src/pulsecore/sndfile-util.h
    sed -ri -e 's/(sndfile_dep = .*)\)/\1, required : false)/' meson.build
    sed -ri -e 's/shared_library/library/g' src/meson.build src/pulse/meson.build
    mkdir -p build && cd build
    meson --prefix=${PREFIX} \
        --buildtype=release \
        --default-library=static \
        -Ddaemon=false \
        -Dclient=true \
        -Ddoxygen=false \
        -Dgcov=false \
        -Dman=false \
        -Dtests=false \
        -Dipv6=true \
        -Dopenssl=enabled \
        --cross-file=/build/cross_file.txt .. 2>&1 | log

    if [ ${PIPESTATUS[0]} -ne 0 ]; then
        exit 1
    fi
    ninja -j$(nproc) && ninja install || exit 1
    echo "Libs.private: -lstdc++ -ldl -lrt" >>${PREFIX}/lib/pkgconfig/libpulse.pc
    echo "Libs.private: -lstdc++ -ldl -lrt" >>${PREFIX}/lib/pkgconfig/libpulse-simple.pc
    rm -rf /build/pulseaudio && cd /build

    CONFIG_ARG="-DSDL_SHARED=OFF \
                -DSDL_STATIC=ON \
                -DSDL_STATIC_PIC=ON \
                -DSDL_TEST=OFF \
                -DSDL_X11=ON \
                -DSDL_X11_SHARED=OFF \
                -DHAVE_XGENERICEVENT=TRUE \
                -DSDL_VIDEO_DRIVER_X11_HAS_XKBKEYCODETOKEYSYM=1 \
                -DSDL_PULSEAUDIO=ON \
                -DSDL_PULSEAUDIO_SHARED=OFF"
else
    # libsamplerate
    fetch-source libsamplerate-0.2.2 8c6d71614621351704f2a7bf6419f800de6fe3575d1e8ff5ea1cbf7faf745f8d /build/libsamplerate || exit 1
    mkdir -p /build/libsamplerate/build && cd /build/libsamplerate/build
    cmake -S .. -B . \
        ${CMAKE_COMMON_ARG} \
        -DBUILD_SHARED_LIBS=OFF -DBUILD_TESTING=OFF -DLIBSAMPLERATE_EXAMPLES=OFF -DLIBSAMPLERATE_INSTALL=ON 2>&1 | log

    if [ ${PIPESTATUS[0]} -ne 0 ]; then
        exit 1
    fi
    make -j$(nproc) && make install || exit 1
    rm -rf /build/libsamplerate

    if [[ ${TARGET_OS} == "linux" ]]; then
        CONFIG_ARG="-DSDL_SHARED=OFF \
                    -DSDL_STATIC=ON \
                    -DSDL_STATIC_PIC=ON \
                    -DSDL_TEST=OFF \
                    -DSDL_X11=OFF \
                    -DSDL_X11_SHARED=OFF \
                    -DHAVE_XGENERICEVENT=FALSE \
                    -DSDL_VIDEO_DRIVER_X11_HAS_XKBKEYCODETOKEYSYM=0 \
                    -DSDL_PULSEAUDIO=OFF \
                    -DSDL_PULSEAUDIO_SHARED=OFF"
    elif [[ ${TARGET_OS} == "darwin" ]]; then
        CONFIG_ARG="-DSDL_SHARED=OFF \
                    -DSDL_STATIC=ON \
                    -DSDL_STATIC_PIC=ON \
                    -DSDL_X11=OFF \
                    -DSDL_PULSEAUDIO=OFF \
                    -DSDL_JOYSTICK=OFF \
                    -DSDL_HAPTIC=OFF \
                    -DWITH_SYSROOT=${SDK_PATH}"
    elif [[ ${TARGET_OS} == "freebsd" ]]; then
        # X11 must stay off: SDL's cmake finds the HOST X11 headers in
        # /usr/include and the resulting -I/usr/include shadows the sysroot's
        # libc headers with glibc's; audio uses the sysroot's OSS headers
        CONFIG_ARG="-DSDL_SHARED=OFF \
                    -DSDL_STATIC=ON \
                    -DSDL_STATIC_PIC=ON \
                    -DSDL_TEST=OFF \
                    -DSDL_X11=OFF \
                    -DSDL_X11_SHARED=OFF \
                    -DSDL_PULSEAUDIO=OFF \
                    -DSDL_PULSEAUDIO_SHARED=OFF"
    fi
fi

# sdl2
cd /build/sdl2
mkdir -p build && cd build
cmake -S .. -B . \
    ${CMAKE_COMMON_ARG} \
    ${CONFIG_ARG} 2>&1 | log

if [ ${PIPESTATUS[0]} -ne 0 ]; then
    exit 1
fi
make -j$(nproc) && make install || exit 1

if [[ ${TARGET_OS} == "darwin" || ${TARGET_OS} == "freebsd" ]]; then
    sed -ri -e 's/\-Wl,\-\-no\-undefined.*//' -e 's/ \-l\/.+?\.a//g' ${PREFIX}/lib/pkgconfig/sdl2.pc
elif [[ ${TARGET_OS} == "linux" ]]; then
    sed -ri -e 's/\-Wl,\-\-no\-undefined.*//' -e 's/ \-l\/.+?\.a//g' ${PREFIX}/lib/pkgconfig/sdl2.pc
    echo "Libs.private: -lstdc++" >>${PREFIX}/lib/pkgconfig/sdl2.pc
    if [[ ${ARCH} == "x86_64" ]]; then
        echo 'Requires: libpulse-simple xxf86vm xscrnsaver xrandr xfixes xi xinerama xcursor' >>${PREFIX}/lib/pkgconfig/sdl2.pc
    fi
elif [[ ${TARGET_OS} == "windows" ]]; then
    sed -ri -e 's/\-Wl,\-\-no\-undefined.*//' -e 's/ \-mwindows//g' -e 's/ \-lSDL2main//g' -e 's/ \-Dmain=SDL_main//g' ${PREFIX}/lib/pkgconfig/sdl2.pc
fi

sed -ri -e 's/ -lSDL2//g' -e 's/Libs: /Libs: -lSDL2 /' ${PREFIX}/lib/pkgconfig/sdl2.pc
echo 'Requires: samplerate' >>${PREFIX}/lib/pkgconfig/sdl2.pc
rm -rf /build/sdl2 && cd /build

add_enable "--enable-sdl2"

exit 0
