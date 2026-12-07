#!/bin/bash

if [[ ${TARGET_OS} == "linux" || ${TARGET_OS} == "windows" || ${ARCH} == "arm64" || ${ARCH} == "aarch64" ]]; then
	exit 255;
fi

# Versions
LIBRSVG_VERSION=2.63.4
GLIB_VERSION=2.90.2
CAIRO_VERSION=1.18.6
PANGO_VERSION=1.58.3
GDK_PIXBUF_VERSION=2.44.8
PIXMAN_VERSION=0.46.4
LIBFFI_VERSION=3.8.3
PCRE2_VERSION=10.49

# Store original flags
ORIG_CFLAGS="${CFLAGS}"
ORIG_CXXFLAGS="${CXXFLAGS}"
ORIG_LDFLAGS="${LDFLAGS}"

clear_log() {
	rm -f /ffmpeg_build.log
	touch /ffmpeg_build.log
}

#---------------------------------------------------------------------------------------------------------#
# Build libffi (required by glib2)
#---------------------------------------------------------------------------------------------------------#
build_libffi() {
    clear_log
    log "Building libffi ${LIBFFI_VERSION}..."
    
    cd /build
    rm -rf libffi libffi-${LIBFFI_VERSION}
    
    # Use tarball release which includes pre-generated configure script
    if ! fetch-pinned libffi.tar.gz ec4eced49619165c5a18a66b00a0a501250e74eb1b0e7b6547c8beabf95a98e2 \
        https://github.com/NoMercy-CI-Mirrors/sources/releases/download/libffi-${LIBFFI_VERSION}/libffi-${LIBFFI_VERSION}.tar.gz \
        https://github.com/libffi/libffi/releases/download/v${LIBFFI_VERSION}/libffi-${LIBFFI_VERSION}.tar.gz; then
        log "libffi ${LIBFFI_VERSION}: no source served the pinned tarball"
        return 1
    fi
    
    tar -xzf libffi.tar.gz >/dev/null 2>&1
    rm -f libffi.tar.gz
    mv libffi-${LIBFFI_VERSION} libffi
    cd libffi

    ./configure --prefix=${PREFIX} \
        --enable-static \
        --disable-shared \
        --disable-docs \
        --disable-exec-static-tramp \
        --host=${CROSS_PREFIX%-} 2>&1 | log -a

    if [ ${PIPESTATUS[0]} -ne 0 ]; then
        log "libffi configure failed"
        return 1
    fi

    make -j$(nproc) && make install
    if [ $? -ne 0 ]; then
        log "libffi build failed"
        return 1
    fi

    if [[ -f ${PREFIX}/lib/pkgconfig/libffi.pc ]]; then
        echo "Libs.private: -lstdc++" >> ${PREFIX}/lib/pkgconfig/libffi.pc
    fi
    rm -rf /build/libffi
    log "libffi built successfully"
    return 0
}

#---------------------------------------------------------------------------------------------------------#
# Build pcre2 (required by glib2)
#---------------------------------------------------------------------------------------------------------#
build_pcre2() {
    clear_log
    log "Building pcre2 ${PCRE2_VERSION}..."
    
    cd /build
    # Every clone below goes through `retry` (installed by ffmpeg-base) and stops
    # the script when it still fails. gitlab.gnome.org answers 503 now and then;
    # on 2026-10-05 one did, the gdk-pixbuf clone produced nothing, `cd` failed
    # silently and meson ran in the wrong directory, so the build died on
    # "Neither directory '..' nor directory None contain a build file
    # meson.build" instead of naming the download.
    if [[ ! -d pcre2 ]]; then
        fetch-source pcre2-${PCRE2_VERSION}-darwin b6cb4b37a9184202dc365eea3b3f73a1d0e80b8539086450d705d93a7881b08d pcre2 || {
            log "pcre2: fetching the source failed"
            exit 1
        }
    fi
    cd pcre2
    # The JIT this build enables (PCRE2_SUPPORT_JIT=ON) is sljit, a git
    # submodule since pcre2 10.45: a plain clone has an empty deps/sljit and
    # pcre2_jit_compile.c stops at its #include of sljitLir.c. The source
    # from the mirror holds the submodule.
    if [[ ! -f deps/sljit/sljit_src/sljitLir.c ]]; then
        log "pcre2: deps/sljit/sljit_src/sljitLir.c is missing from the source"
        exit 1
    fi
    
    mkdir -p build && cd build
    cmake -S .. -B . \
        ${CMAKE_COMMON_ARG} \
        -DPCRE2_BUILD_PCRE2GREP=OFF \
        -DPCRE2_BUILD_TESTS=OFF \
        -DPCRE2_SUPPORT_UNICODE=ON \
        -DPCRE2_SUPPORT_JIT=ON 2>&1 | log -a

    if [ ${PIPESTATUS[0]} -ne 0 ]; then
        log "pcre2 configure failed"
        return 1
    fi

    # Checked through PIPESTATUS, with make's own output in the log: the error
    # of a failed pcre2 build used to go nowhere (the 10.49 sljit case).
    make -j$(nproc) 2>&1 | log -a
    if [ ${PIPESTATUS[0]} -ne 0 ]; then
        log "pcre2 build failed"
        return 1
    fi
    make install 2>&1 | log -a
    if [ ${PIPESTATUS[0]} -ne 0 ]; then
        log "pcre2 install failed"
        return 1
    fi

    # Ensure pkgconfig files exist
    for pc in libpcre2-8 libpcre2-16 libpcre2-32 libpcre2-posix; do
        if [[ -f ${PREFIX}/lib/pkgconfig/${pc}.pc ]]; then
            echo "Libs.private: -lstdc++" >> ${PREFIX}/lib/pkgconfig/${pc}.pc
        fi
    done

    rm -rf /build/pcre2
    log "pcre2 built successfully"
    return 0
}

#---------------------------------------------------------------------------------------------------------#
# Build glib2 (required by cairo, pango, gdk-pixbuf, librsvg)
#---------------------------------------------------------------------------------------------------------#
build_glib2() {
    clear_log
    log "Building glib2 ${GLIB_VERSION}..."
    
    cd /build
    if [[ ! -d glib ]]; then
        fetch-source glib-${GLIB_VERSION}-darwin 98dec6f63c37570b830ec1bb724819b4a1fe766b05f4303b1f34119de962ae77 glib || {
            log "glib: fetching the source failed"
            exit 1
        }
    fi
    cd glib

    # CVE-2026-140063 (GDBus): the fix is on glib's main branch and in no
    # stable release. The patch must apply, and the fix must be in the tree
    # afterwards. A tree that already has it is left alone.
    if [[ $(grep -c 'g_try_realloc (worker->read_buffer, allocated_size)' gio/gdbusprivate.c) -ne 1 ]]; then
        git apply /scripts/includes/glib-gdbus-read-buffer.patch || {
            log "glib2 ${GLIB_VERSION}: glib-gdbus-read-buffer.patch does not apply"
            exit 1
        }
    fi
    if [[ $(grep -c 'g_try_realloc (worker->read_buffer, allocated_size)' gio/gdbusprivate.c) -ne 1 ]]; then
        log "glib2 ${GLIB_VERSION}: the GDBus read-buffer fix (CVE-2026-140063) is not in gio/gdbusprivate.c after applying the patch"
        exit 1
    fi

    # CVE-2026-86469 (g_file_replace with G_FILE_CREATE_REPLACE_DESTINATION):
    # the fix is on glib's main branch since 2026-11-30 and in no release.
    # Same rule.
    if [[ $(grep -c 'g_assert (!replace_destination_set);' gio/glocalfileoutputstream.c) -ne 1 ]]; then
        git apply /scripts/includes/glib-replace-destination-overwrite.patch || {
            log "glib2 ${GLIB_VERSION}: glib-replace-destination-overwrite.patch does not apply"
            exit 1
        }
    fi
    if [[ $(grep -c 'g_assert (!replace_destination_set);' gio/glocalfileoutputstream.c) -ne 1 ]]; then
        log "glib2 ${GLIB_VERSION}: the replace-destination fix (CVE-2026-86469) is not in gio/glocalfileoutputstream.c after applying the patch"
        exit 1
    fi

    # Create meson cross file additions for glib
    local glib_cross_file="/build/glib_cross_file.txt"
    cp /build/cross_file.txt "${glib_cross_file}"
    
    # For macOS, add objc and objcpp compilers to [binaries] section
    # Add objc compilers right after the [binaries] section header
    sed -i "s/^\[binaries\]$/[binaries]\nobjc = '${CROSS_PREFIX}clang'\nobjcpp = '${CROSS_PREFIX}clang++'/" "${glib_cross_file}"
    # glib 2.88 asks meson for host_machine.subsystem() on darwin, which a
    # cross build only has when the cross file names it.
    if ! grep -q "^subsystem *=" "${glib_cross_file}"; then
        sed -i "s/^system = 'darwin'$/system = 'darwin'\nsubsystem = 'macos'/" "${glib_cross_file}"
    fi
    if ! grep -q "^subsystem = 'macos'$" "${glib_cross_file}"; then
        log "glib2: could not add subsystem = 'macos' to ${glib_cross_file}"
        return 1
    fi
    
    # Add glib-specific properties using built-in options (meson 1.0+ style)
    {
        echo ""
        echo "[built-in options]"
        echo "c_args = ['-I${PREFIX}/include']"
        echo "c_link_args = ['-L${PREFIX}/lib']"
    } >> "${glib_cross_file}"

    mkdir -p build && cd build
    meson setup --prefix=${PREFIX} \
        --buildtype=release \
        --default-library=static \
        -Dtests=false \
        -Dglib_debug=disabled \
        -Dintrospection=disabled \
        -Dnls=disabled \
        -Dlibmount=disabled \
        -Dman-pages=disabled \
        -Ddtrace=false \
        -Dsystemtap=false \
        -Dgtk_doc=false \
        -Dbsymbolic_functions=false \
        -Dforce_posix_threads=true \
        --cross-file="${glib_cross_file}" .. 2>&1 | log -a

    if [ ${PIPESTATUS[0]} -ne 0 ]; then
        log "glib2 configure failed"
        return 1
    fi
    # zlib and pcre2 must be the prefix's (zlib from 03-zlib.sh, pcre2 from
    # build_pcre2 above). glib carries wraps of its own (zlib 1.3.1 and pcre2
    # 10.46 in 2.88.4, both with known CVEs) and falls back to them without a
    # word when a lookup fails; a wrap it fell back to leaves its directory
    # under subprojects/.
    local wrapped
    for wrapped in zlib pcre2; do
        if ls -d ../subprojects/${wrapped}-* >/dev/null 2>&1; then
            log "glib2 took its own ${wrapped} wrap ($(ls -d ../subprojects/${wrapped}-* | tr '\n' ' ')) instead of the prefix's"
            return 1
        fi
    done

    # Two steps, each checked through PIPESTATUS, the way build_cairo below
    # already does it. This was `ninja | log -a && ninja install | log -a`
    # followed by `$?`, which failed twice over: `&&` read the status of the
    # first log, so the install ran even when the build had failed, and `$?`
    # then read the second log. Both are tee, both succeed, so a failed
    # glib2 build was reported as built.
    ninja -j$(nproc) 2>&1 | log -a
    if [ ${PIPESTATUS[0]} -ne 0 ]; then
        log "glib2 build failed"
        return 1
    fi

    ninja install 2>&1 | log -a
    if [ ${PIPESTATUS[0]} -ne 0 ]; then
        log "glib2 install failed"
        return 1
    fi

    # Add private libs to pkgconfig
    for pc in glib-2.0 gobject-2.0 gio-2.0 gmodule-2.0 gthread-2.0; do
        if [[ -f ${PREFIX}/lib/pkgconfig/${pc}.pc ]]; then
            echo "Libs.private: -lstdc++ -lm" >> ${PREFIX}/lib/pkgconfig/${pc}.pc
        fi
    done

    rm -rf /build/glib "${glib_cross_file}"
    log "glib2 built successfully"
    return 0
}

#---------------------------------------------------------------------------------------------------------#
# Build pixman (required by cairo)
#---------------------------------------------------------------------------------------------------------#
build_pixman() {
    clear_log
    log "Building pixman ${PIXMAN_VERSION}..."
    
    cd /build
    if [[ ! -d pixman ]]; then
        fetch-source pixman-${PIXMAN_VERSION}-darwin 50bf977a728d5555230635675e30cbb7d80adcab89544546c681fb70323b7053 pixman || {
            log "pixman: fetching the source failed"
            exit 1
        }
    fi
    cd pixman

    mkdir -p build && cd build
    meson setup --prefix=${PREFIX} \
        --buildtype=release \
        --default-library=static \
        -Dgtk=disabled \
        -Dlibpng=enabled \
        -Dtests=disabled \
        -Ddemos=disabled \
        --cross-file="/build/cross_file.txt" .. 2>&1 | log -a

    if [ ${PIPESTATUS[0]} -ne 0 ]; then
        log "pixman configure failed"
        return 1
    fi

    # Two steps, each checked through PIPESTATUS, the way build_cairo below
    # already does it. This was `ninja | log -a && ninja install | log -a`
    # followed by `$?`, which failed twice over: `&&` read the status of the
    # first log, so the install ran even when the build had failed, and `$?`
    # then read the second log. Both are tee, both succeed, so a failed
    # pixman build was reported as built.
    ninja -j$(nproc) 2>&1 | log -a
    if [ ${PIPESTATUS[0]} -ne 0 ]; then
        log "pixman build failed"
        return 1
    fi

    ninja install 2>&1 | log -a
    if [ ${PIPESTATUS[0]} -ne 0 ]; then
        log "pixman install failed"
        return 1
    fi

    if [[ -f ${PREFIX}/lib/pkgconfig/pixman-1.pc ]]; then
        echo "Libs.private: -lstdc++ -lm -lpng16" >> ${PREFIX}/lib/pkgconfig/pixman-1.pc
    fi

    rm -rf /build/pixman
    log "pixman built successfully"
    return 0
}

#---------------------------------------------------------------------------------------------------------#
# Build cairo
#---------------------------------------------------------------------------------------------------------#
build_cairo() {
    clear_log
    log "Building cairo ${CAIRO_VERSION}..."
    
    cd /build
    if [[ ! -d cairo ]]; then
        fetch-source cairo-${CAIRO_VERSION}-darwin 212f19e0e6d9fff54f12726936edde3936344bacb54556228aa1a5aca14fe3df cairo || {
            log "cairo: fetching the source failed"
            exit 1
        }
    fi
    cd cairo

    local cairo_options="-Dtests=disabled \
        -Dgtk_doc=false \
        -Dspectre=disabled \
        -Dsymbol-lookup=disabled \
        -Dfontconfig=enabled \
        -Dfreetype=enabled \
        -Dpng=enabled \
        -Dzlib=enabled \
        -Dglib=enabled"

    cairo_options="${cairo_options} -Dxlib=disabled -Dxcb=disabled -Dquartz=enabled"

    # Create cairo-specific cross file with libxml2 in link args
    local cairo_cross_file="/build/cairo_cross_file.txt"
    cp /build/cross_file.txt "${cairo_cross_file}"
    
    # For macOS, add objc and objcpp compilers to [binaries] section
    # Add objc compilers right after the [binaries] section header
    sed -i "s/^\[binaries\]$/[binaries]\nobjc = '${CROSS_PREFIX}clang'\nobjcpp = '${CROSS_PREFIX}clang++'/" "${cairo_cross_file}"
    
    # Add libxml2 to link args for fontconfig dependency
    {
        echo ""
        echo "[built-in options]"
        echo "c_args = ['-I${PREFIX}/include', '-I${PREFIX}/include/libxml2']"
        echo "c_link_args = ['-L${PREFIX}/lib', '-lxml2']"
    } >> "${cairo_cross_file}"

    mkdir -p build && cd build
    meson setup --prefix=${PREFIX} \
        --buildtype=release \
        --default-library=static \
        ${cairo_options} \
        --cross-file="${cairo_cross_file}" .. 2>&1 | log -a

    if [ ${PIPESTATUS[0]} -ne 0 ]; then
        log "cairo configure failed"
        return 1
    fi

    ninja -j$(nproc) 2>&1 | log -a
    if [ ${PIPESTATUS[0]} -ne 0 ]; then
        log "cairo build failed"
        return 1
    fi
    
    ninja install 2>&1 | log -a
    if [ ${PIPESTATUS[0]} -ne 0 ]; then
        log "cairo install failed"
        return 1
    fi

    # Fix pkg-config files - cairo-ft needs fontconfig which needs libxml2
    local cairo_private="-lstdc++ -lm -lpixman-1 -lpng16 -lz -lxml2"
    cairo_private="${cairo_private} -framework CoreGraphics -framework CoreFoundation -framework ApplicationServices"
    
    # Update all cairo pc files
    for pc in cairo cairo-fc cairo-ft cairo-png cairo-pdf cairo-ps cairo-svg cairo-script cairo-gobject cairo-quartz; do
        if [[ -f ${PREFIX}/lib/pkgconfig/${pc}.pc ]]; then
            # Remove any existing Libs.private line and add correct one
            sed -i '/^Libs\.private:/d' ${PREFIX}/lib/pkgconfig/${pc}.pc
            echo "Libs.private: ${cairo_private}" >> ${PREFIX}/lib/pkgconfig/${pc}.pc
        fi
    done
    
    # For static linking, cairo-ft.pc needs the actual libs on the Libs: line for link tests to work
    # Meson link tests don't use Libs.private
    if [[ -f ${PREFIX}/lib/pkgconfig/cairo-ft.pc ]]; then
        # Add fontconfig, freetype, and their deps directly to Libs line
        sed -i "s|^Libs: \(.*\)|Libs: \1 -L${PREFIX}/lib -lfontconfig -lfreetype -lxml2 -lexpat|" ${PREFIX}/lib/pkgconfig/cairo-ft.pc
    fi

    rm -rf /build/cairo "${cairo_cross_file}"
    log "cairo built successfully"
    return 0
}

#---------------------------------------------------------------------------------------------------------#
# Build pango
#---------------------------------------------------------------------------------------------------------#
build_pango() {
    clear_log
    log "Building pango ${PANGO_VERSION}..."
    
    cd /build
    if [[ ! -d pango ]]; then
        fetch-source pango-${PANGO_VERSION}-darwin 8443c529422b094df73f291c0455608b6bfc9999e4e492766d017930e1f94e8b pango || {
            log "pango: fetching the source failed"
            exit 1
        }
    fi
    cd pango

    # Create pango-specific cross file with additional link args for static deps
    local pango_cross_file="/build/pango_cross_file.txt"
    cp /build/cross_file.txt "${pango_cross_file}"

    # pango 1.58 asks meson for three things 1.54 did not: an Objective-C
    # compiler (add_languages('objc')), host_machine.subsystem(), and, with a
    # quartz cairo, a Cocoa viewer under utils/ that needs a
    # glib-compile-resources this builder can run (the one in the prefix is a
    # Mach-O file). The first two go into the cross file; utils/ is the
    # command-line viewer, which is not installed into any archive, so it is
    # left out. Each edit is checked: a change of pango's build files must stop
    # here and not silently do nothing.
    sed -i "s/^\[binaries\]$/[binaries]\nobjc = '${CROSS_PREFIX}clang'/" "${pango_cross_file}"
    sed -i "s/^system = 'darwin'$/system = 'darwin'\nsubsystem = 'macos'/" "${pango_cross_file}"
    if ! grep -q "^objc = " "${pango_cross_file}" || ! grep -q "^subsystem = 'macos'$" "${pango_cross_file}"; then
        log "pango: the cross file did not take the objc compiler or the subsystem"
        return 1
    fi
    if [ "$(grep -c "^subdir('utils')$" meson.build)" != 1 ]; then
        log "pango ${PANGO_VERSION}: subdir('utils') is not in meson.build exactly once"
        return 1
    fi
    sed -i "/^subdir('utils')$/d" meson.build
    
    # Add all required static library dependencies for link tests to pass
    {
        echo ""
        echo "[built-in options]"
        echo "c_args = ['-I${PREFIX}/include', '-I${PREFIX}/include/cairo', '-I${PREFIX}/include/freetype2', '-I${PREFIX}/include/fontconfig', '-I${PREFIX}/include/libxml2']"
        echo "c_link_args = ['-L${PREFIX}/lib', '-lfontconfig', '-lfreetype', '-lxml2', '-lexpat', '-lpng16', '-lz', '-lbz2', '-lharfbuzz']"
    } >> "${pango_cross_file}"

    mkdir -p build && cd build
    meson setup --prefix=${PREFIX} \
        --buildtype=release \
        --default-library=static \
        -Dintrospection=disabled \
        -Dgtk_doc=false \
        -Dfontconfig=enabled \
        -Dfreetype=enabled \
        -Dcairo=enabled \
        -Dlibthai=disabled \
        -Dsysprof=disabled \
        -Dbuild-testsuite=false \
        -Dbuild-examples=false \
        --cross-file="${pango_cross_file}" .. 2>&1 | log -a

    if [ ${PIPESTATUS[0]} -ne 0 ]; then
        log "pango configure failed"
        return 1
    fi

    # Two steps, each checked through PIPESTATUS, the way build_cairo below
    # already does it. This was `ninja | log -a && ninja install | log -a`
    # followed by `$?`, which failed twice over: `&&` read the status of the
    # first log, so the install ran even when the build had failed, and `$?`
    # then read the second log. Both are tee, both succeed, so a failed
    # pango build was reported as built.
    ninja -j$(nproc) 2>&1 | log -a
    if [ ${PIPESTATUS[0]} -ne 0 ]; then
        log "pango build failed"
        return 1
    fi

    ninja install 2>&1 | log -a
    if [ ${PIPESTATUS[0]} -ne 0 ]; then
        log "pango install failed"
        return 1
    fi

    for pc in pango pangocairo pangoft2; do
        if [[ -f ${PREFIX}/lib/pkgconfig/${pc}.pc ]]; then
            echo "Libs.private: -lstdc++ -lm" >> ${PREFIX}/lib/pkgconfig/${pc}.pc
        fi
    done

    rm -rf /build/pango "${pango_cross_file}"
    log "pango built successfully"
    return 0
}

#---------------------------------------------------------------------------------------------------------#
# Build gdk-pixbuf
#---------------------------------------------------------------------------------------------------------#
build_gdk_pixbuf() {
    clear_log
    log "Building gdk-pixbuf ${GDK_PIXBUF_VERSION}..."
    
    cd /build
    if [[ ! -d gdk-pixbuf ]]; then
        fetch-source gdk-pixbuf-${GDK_PIXBUF_VERSION}-darwin 9c407533bffd631910237e2a31de20261f10d184e29791a82e12d6cb343cac94 gdk-pixbuf || {
            log "gdk-pixbuf: fetching the source failed"
            exit 1
        }
    fi
    cd gdk-pixbuf

    # Create gdk-pixbuf specific cross file
    local gdkpixbuf_cross_file="/build/gdkpixbuf_cross_file.txt"
    cp /build/cross_file.txt "${gdkpixbuf_cross_file}"
    
    # Add include paths but be careful with link args - they can break meson's function detection
    {
        echo ""
        echo "[built-in options]"
        echo "c_args = ['-I${PREFIX}/include', '-I${PREFIX}/include/glib-2.0', '-I${PREFIX}/lib/glib-2.0/include']"
    } >> "${gdkpixbuf_cross_file}"

    mkdir -p build && cd build
    meson setup --prefix=${PREFIX} \
        --buildtype=release \
        --default-library=static \
        -Dbuiltin_loaders=all \
        -Dgtk_doc=false \
        -Dintrospection=disabled \
        -Dman=false \
        -Dinstalled_tests=false \
        -Dtests=false \
        -Dpng=enabled \
        -Djpeg=disabled \
        -Dtiff=disabled \
        --cross-file="${gdkpixbuf_cross_file}" .. 2>&1 | log -a

    if [ ${PIPESTATUS[0]} -ne 0 ]; then
        log "gdk-pixbuf configure failed"
        return 1
    fi

    # Build only the static library target - utilities may fail due to static linking issues
    # but we only need the library for librsvg
    ninja -j$(nproc) gdk-pixbuf/libgdk_pixbuf-2.0.a 2>&1 | log -a
    if [ ${PIPESTATUS[0]} -ne 0 ]; then
        log "gdk-pixbuf library build failed"
        return 1
    fi
    
    # Try full install, but if it fails due to utilities, do manual install
    ninja install 2>&1 | log -a
    if [ ${PIPESTATUS[0]} -ne 0 ]; then
        log "Full install failed, doing manual library install..."
        # Manual install of just what we need
        cp gdk-pixbuf/libgdk_pixbuf-2.0.a ${PREFIX}/lib/
        mkdir -p ${PREFIX}/include/gdk-pixbuf-2.0/gdk-pixbuf
        cp ../gdk-pixbuf/*.h ${PREFIX}/include/gdk-pixbuf-2.0/gdk-pixbuf/
        cp gdk-pixbuf/*.h ${PREFIX}/include/gdk-pixbuf-2.0/gdk-pixbuf/
        
        # Create pkg-config file
        {
            echo "prefix=${PREFIX}"
            echo "exec_prefix=\${prefix}"
            echo "libdir=\${exec_prefix}/lib"
            echo "includedir=\${prefix}/include"
            echo ""
            echo "Name: GdkPixbuf"
            echo "Description: Image loading and scaling"
            echo "Version: ${GDK_PIXBUF_VERSION}"
            echo "Requires: glib-2.0 >= 2.56.0, gobject-2.0 >= 2.56.0, gio-2.0 >= 2.56.0"
            echo "Libs: -L\${libdir} -lgdk_pixbuf-2.0"
            echo "Libs.private: -lm -lpng16 -lz"
            echo "Cflags: -I\${includedir}/gdk-pixbuf-2.0"
        } > ${PREFIX}/lib/pkgconfig/gdk-pixbuf-2.0.pc
    fi

    if [[ -f ${PREFIX}/lib/pkgconfig/gdk-pixbuf-2.0.pc ]]; then
        # Ensure private libs are set
        if ! grep -q "Libs.private:" ${PREFIX}/lib/pkgconfig/gdk-pixbuf-2.0.pc; then
            echo "Libs.private: -lc++ -lm -lpng16 -lz" >> ${PREFIX}/lib/pkgconfig/gdk-pixbuf-2.0.pc
        fi
    fi

    rm -rf /build/gdk-pixbuf "${gdkpixbuf_cross_file}"
    log "gdk-pixbuf built successfully"
    return 0
}

#---------------------------------------------------------------------------------------------------------#
# Build librsvg
#---------------------------------------------------------------------------------------------------------#
build_librsvg() {
    clear_log
    log "Building librsvg ${LIBRSVG_VERSION}..."
    
    cd /build
    if [[ ! -d librsvg ]]; then
        fetch-source librsvg-${LIBRSVG_VERSION}-darwin 04bac9c7d938cbcf56b20a4d6ddf1fbb0da8c2b28ae087ef4ed24f3da1cf7669 librsvg || {
            log "librsvg: fetching the source failed"
            exit 1
        }
    fi
    cd librsvg

    # url 2.5.8 in librsvg 2.63.4's Cargo.lock has an advisory with a fixed
    # release (RUSTSEC-2026-0592, fixed in 2.5.9) and ends up in the static
    # library: move that crate alone in the lock file and check that it
    # took. The same step and the reasons are in scripts/50-librsvg.sh.
    cargo update -p url --precise 2.5.9 2>&1 | log -a
    if [ ${PIPESTATUS[0]} -ne 0 ]; then
        log "librsvg: cargo update -p url --precise 2.5.9 failed"
        exit 1
    fi
    if ! grep -A1 '^name = "url"$' Cargo.lock | grep -q '^version = "2.5.9"$'; then
        log "librsvg: Cargo.lock does not have url 2.5.9 after cargo update"
        exit 1
    fi

    # Set Rust target based on platform
    local RUST_TARGET=""
    local CARGO_TARGET_DIR=""
    
    if [[ "${ARCH}" == "arm64" && "${TARGET_OS}" == "darwin" ]]; then
        RUST_TARGET="aarch64-apple-darwin"
    elif [[ "${ARCH}" == "x86_64" && "${TARGET_OS}" == "darwin" ]]; then
        RUST_TARGET="x86_64-apple-darwin"
    fi

    # Ensure the Rust target is installed
    rustup target add ${RUST_TARGET} >/dev/null 2>&1

    # Set up Cargo configuration for cross-compilation
    mkdir -p .cargo

    # For Darwin, we need to avoid duplicate Rust runtime symbols with librav1e
    # Use panic=abort to avoid the duplicate rust_eh_personality symbol
    local DARWIN_RUSTFLAGS=""
    DARWIN_RUSTFLAGS="[\"-C\", \"panic=abort\", \"-C\", \"lto=thin\"]"
    {
        echo "[target.${RUST_TARGET}]"
        echo "linker = \"${CC}\""
        echo "ar = \"${AR}\""
        echo "rustflags = ${DARWIN_RUSTFLAGS}"
        echo ""
        echo "[build]"
        echo "target = \"${RUST_TARGET}\""
        echo ""
        echo "[profile.release]"
        echo "lto = true"
        echo "codegen-units = 1"
        echo "opt-level = 3"
        echo "panic = \"abort\""
    } > .cargo/config.toml

    # Export necessary environment variables for Rust cross-compilation
    export CARGO_TARGET_DIR="/build/librsvg/target"
    export PKG_CONFIG_ALLOW_CROSS=1
    export PKG_CONFIG_PATH="${PREFIX}/lib/pkgconfig"

    # Set linker environment variable for the specific target
    local TARGET_UPPER=$(echo "${RUST_TARGET}" | tr '[:lower:]-' '[:upper:]_')
    export "CARGO_TARGET_${TARGET_UPPER}_LINKER"="${CC}"

    # For Darwin, set RUSTFLAGS to use panic=abort to avoid duplicate rust_eh_personality
    export RUSTFLAGS="-C panic=abort -C lto=thin -C opt-level=3"
    # Configure with meson
    mkdir -p build && cd build
    
    local rsvg_options="-Dintrospection=disabled \
        -Dpixbuf=enabled \
        -Dpixbuf-loader=disabled \
        -Ddocs=disabled \
        -Dvala=disabled \
        -Dtests=false \
        -Dtriplet=${RUST_TARGET}"

    meson setup --prefix=${PREFIX} \
        --buildtype=release \
        --default-library=static \
        ${rsvg_options} \
        --cross-file="/build/cross_file.txt" .. 2>&1 | log -a

    if [ ${PIPESTATUS[0]} -ne 0 ]; then
        log "librsvg configure failed"
        return 1
    fi

    # Build only the library target - rsvg-convert may fail due to -lstdc++ issue on macOS
    # We only need the library for FFmpeg
    ninja rsvg/librsvg-2.a 2>&1 | log -a
    if [ ${PIPESTATUS[0]} -ne 0 ]; then
        log "librsvg library build failed"
        return 1
    fi
    
    # Try full install, but if it fails do manual install of the library
    ninja install 2>&1 | log -a
    if [ ${PIPESTATUS[0]} -ne 0 ]; then
        log "Full install failed, doing manual library install..."
        
        # Find and copy the static library
        local rsvg_lib=$(find /build/librsvg/build -name "librsvg*.a" -type f 2>/dev/null | head -1)
        if [[ -n "${rsvg_lib}" ]]; then
            cp "${rsvg_lib}" ${PREFIX}/lib/librsvg-2.a
            log "Copied library: ${rsvg_lib}"
        fi
    fi
    
    # Always ensure headers are installed - search multiple possible locations
    if [[ ! -f ${PREFIX}/include/librsvg-2.0/librsvg/rsvg.h ]]; then
        log "Headers missing, searching for them..."
        mkdir -p ${PREFIX}/include/librsvg-2.0/librsvg
        
        # Log what we find
        log "Searching for rsvg.h in source tree..."
        find /build/librsvg -name "rsvg.h" -type f 2>/dev/null 2>&1 | log -a
        
        # Try multiple possible source locations for librsvg 2.61
        local header_dirs=(
            "/build/librsvg/include"
            "/build/librsvg/include/librsvg"
            "/build/librsvg/librsvg"
            "/build/librsvg/rsvg"
            "/build/librsvg/build/include"
            "/build/librsvg/build/include/librsvg"
            "/build/librsvg/build/librsvg"
            "/build/librsvg/build/rsvg"
        )
        
        for dir in "${header_dirs[@]}"; do
            if [[ -d "$dir" ]]; then
                log "Checking $dir for headers..."
                cp "$dir"/*.h ${PREFIX}/include/librsvg-2.0/librsvg/ 2>/dev/null && \
                    log "Copied headers from $dir"
            fi
        done
        
        # If still no rsvg.h, do a broad search and copy
        if [[ ! -f ${PREFIX}/include/librsvg-2.0/librsvg/rsvg.h ]]; then
            log "Still no rsvg.h, doing broad search..."
            local found_rsvg=$(find /build/librsvg -name "rsvg.h" -type f 2>/dev/null | head -1)
            if [[ -n "${found_rsvg}" ]]; then
                local header_dir=$(dirname "${found_rsvg}")
                log "Found rsvg.h in: ${header_dir}"
                cp "${header_dir}"/*.h ${PREFIX}/include/librsvg-2.0/librsvg/ 2>/dev/null
            fi
        fi
        
        # Also look for generated headers (rsvg-version.h, librsvg-features.h, etc.)
        find /build/librsvg/build -name "*.h" -type f 2>/dev/null | while read hfile; do
            local hname=$(basename "$hfile")
            if [[ "$hname" == *rsvg* ]] || [[ "$hname" == *librsvg* ]]; then
                cp "$hfile" ${PREFIX}/include/librsvg-2.0/librsvg/ 2>/dev/null
                log "Copied generated header: $hfile"
            fi
        done
    fi
    
    # Create pkg-config file if not present
    if [[ ! -f ${PREFIX}/lib/pkgconfig/librsvg-2.0.pc ]]; then
        {
            echo "prefix=${PREFIX}"
            echo "exec_prefix=\${prefix}"
            echo "libdir=\${exec_prefix}/lib"
            echo "includedir=\${prefix}/include"
            echo ""
            echo "Name: librsvg"
            echo "Description: SVG rendering library"
            echo "Version: ${LIBRSVG_VERSION}"
            echo "Requires: glib-2.0 >= 2.50.0, gio-2.0, gdk-pixbuf-2.0, cairo, pangocairo, libxml-2.0"
            echo "Libs: -L\${libdir} -lrsvg-2"
            echo "Cflags: -I\${includedir} -I\${includedir}/librsvg-2.0"
        } > ${PREFIX}/lib/pkgconfig/librsvg-2.0.pc
    fi
    
    # Verify installation
    log "Verifying librsvg installation..."
    ls -la ${PREFIX}/include/librsvg-2.0/librsvg/ >> /ffmpeg_build.log 2>&1
    ls -la ${PREFIX}/lib/librsvg*.a >> /ffmpeg_build.log 2>&1

    # Handle Rust symbol conflicts with librav1e
    if [[ -f ${PREFIX}/lib/librsvg-2.a ]]; then        
        # Verify the library has the expected API symbols
        log "Verifying librsvg API symbols..."
        local NM_TOOL="${NM:-${CROSS_PREFIX}nm}"
        if ${NM_TOOL} ${PREFIX}/lib/librsvg-2.a 2>/dev/null | grep -q "rsvg_handle_new_from_data"; then
            log "librsvg API symbols verified OK"
        else
            log "WARNING: rsvg_handle_new_from_data not found in library!"
            log "Library contents:"
            ${NM_TOOL} ${PREFIX}/lib/librsvg-2.a 2>/dev/null | grep -i rsvg | head -20 >> /ffmpeg_build.log
        fi
    fi

    # Update pkgconfig file
    local rsvg_pc="${PREFIX}/lib/pkgconfig/librsvg-2.0.pc"
    if [[ -f "${rsvg_pc}" ]]; then
        # Ensure Cflags has both paths:
        # -I${includedir} for FFmpeg's <librsvg-2.0/librsvg/rsvg.h>
        # -I${includedir}/librsvg-2.0 for internal includes like <librsvg/rsvg-features.h>
        
        # First normalize to just -I${includedir}/librsvg-2.0 if that's what's there
        # Then add both paths
        if ! grep -q "\-I\${includedir} " "${rsvg_pc}" && ! grep -q "\-I${PREFIX}/include " "${rsvg_pc}"; then
            # Need to add the base includedir path
            sed -i.bak "s|Cflags:.*|Cflags: -I\${includedir} -I\${includedir}/librsvg-2.0|" "${rsvg_pc}"
            rm -f "${rsvg_pc}.bak"
        fi
        
        local rsvg_private="-lc++ -lm"
        rsvg_private="${rsvg_private} -framework Security -framework CoreFoundation"
        
        # Check if Libs.private already exists
        if ! grep -q "Libs.private:" "${rsvg_pc}"; then
            echo "Libs.private: ${rsvg_private}" >> "${rsvg_pc}"
        fi
    fi

    rm -rf /build/librsvg
    log "librsvg built successfully"
    return 0
}

#---------------------------------------------------------------------------------------------------------#
# Main build sequence
#---------------------------------------------------------------------------------------------------------#

# Build dependencies in order
clear_log
log "Starting librsvg dependency chain build..."

# 1. libffi (for glib)
build_libffi || {
    log "Failed to build libffi"
    exit 1
}

# 2. pcre2 (for glib)
build_pcre2 || {
    log "Failed to build pcre2"
    exit 1
}

# 3. glib2 (core dependency)
build_glib2 || {
    log "Failed to build glib2"
    exit 1
}

# 4. pixman (for cairo)
build_pixman || {
    log "Failed to build pixman"
    exit 1
}

# 5. cairo
build_cairo || {
    log "Failed to build cairo"
    exit 1
}

# 6. pango
build_pango || {
    log "Failed to build pango"
    exit 1
}

# 7. gdk-pixbuf
build_gdk_pixbuf || {
    log "Failed to build gdk-pixbuf"
    exit 1
}

# 8. librsvg
build_librsvg || {
    log "Failed to build librsvg"
    exit 1
}

# Restore original flags
CFLAGS="${ORIG_CFLAGS}"
CXXFLAGS="${ORIG_CXXFLAGS}"
LDFLAGS="${ORIG_LDFLAGS}"

# Add librsvg to FFmpeg enables
add_enable "--enable-librsvg"

# Add extra library flags for linking
add_extralib "-Wl,-dead_strip -Wl,-multiply_defined,suppress -lrsvg-2 -lcairo -lpango-1.0 -lpangocairo-1.0 -lgdk_pixbuf-2.0 -lgio-2.0 -lgobject-2.0 -lglib-2.0 -lpixman-1 -lffi -lpcre2-8 -framework Security -framework CoreFoundation -framework CoreGraphics"

log "librsvg build chain completed successfully"

exit 0