#!/bin/bash

if [[ ${TARGET_OS} == "darwin" || ${TARGET_OS} == "freebsd" || ${ARCH} == "arm64" || ${ARCH} == "aarch64" ]]; then
	# freebsd: librsvg is Rust and the x86_64-unknown-freebsd cargo target is not set up
	exit 255;
fi

#region Set library versions
LIBPCRE2_VERSION="10.49"
LIBGLIB_VERSION="2.90.2"
LIBFFI_VERSION="3.8.3"
LIBPIXMAN_VERSION="0.46.4"
LIBCAIRO_VERSION="1.18.6"
LIBPANGO_VERSION="1.58.3"
LIBGDKPIXBUF_VERSION="2.44.8"
LIBRSVG_VERSION="2.63.4"
#endregion

# pcre2 for every platform this script builds (it used to be Windows only): glib
# takes it from the prefix, not from its own pcre2 wrap, whose 10.44/10.46 carry
# CVE-2026-86145, -89156, -89160, -89161 and -103111 (fixed in 10.48/10.49).
#region pcre2 (required by glib for regex support)
cd /build

# Download pcre2 source code
if [ ! -d "/build/pcre2" ]; then
	echo "Downloading pcre2..."
	fetch-source pcre2-${LIBPCRE2_VERSION} c957836f27db18fabdf0b9179f181407cfb955808c3d4f32c8e5e3b6a3ddd5af pcre2 || exit 1
fi

cd /build/pcre2

# Configure and build pcre2
./autogen.sh --prefix=${PREFIX} \
	--enable-static \
	--disable-shared \
	--host=${CROSS_PREFIX%-} \
	--enable-pcre2-16 \
	--enable-pcre2-32 \
	--disable-pcre2grep-libz \
	--disable-pcre2grep-libbz2 \
	--disable-pcre2test-libreadline >/dev/null 2>&1

./configure --prefix=${PREFIX} \
	--enable-static \
	--disable-shared \
	--host=${CROSS_PREFIX%-} \
	--enable-pcre2-16 \
	--enable-pcre2-32 \
	--disable-pcre2grep-libz \
	--disable-pcre2grep-libbz2 \
	--disable-pcre2test-libreadline 2>&1 | log

if [ ${PIPESTATUS[0]} -ne 0 ]; then
	log "pcre2 configure failed"
	exit 1
fi

make -j$(nproc) 2>&1 | log -a
if [ ${PIPESTATUS[0]} -ne 0 ]; then
	log "pcre2 build failed"
	exit 1
fi

make install >/dev/null 2>&1

if [ ! -f "${PREFIX}/lib/pkgconfig/libpcre2-8.pc" ]; then
	log "pcre2 install failed"
	exit 1
fi

rm -rf /build/pcre2
#endregion

if [ ${TARGET_OS} == "windows" ]; then

	#region gettext (required by glib for localization)
	cd /build
	# Checked against a pinned SHA-256 before anything unpacks it. These two
	# tarballs were fetched with wget and used unverified, so whatever the mirror
	# served went into the Windows build. GNU and libexpat publish signatures but
	# no SHA-256 for these releases, so the values below were computed from the
	# downloads on 2026-10-04: they pin what was served that day and catch any
	# later change, which is the guarantee that was missing. Bump them together
	# with the version in the URL.
	# From our own copy on GitHub (NoMercy-CI-Mirrors/sources, one release per
	# file). On 2026-10-06 ftp.gnu.org refused every connection and the
	# windows-x86_64 build stopped here without a word in its log. The pinned
	# SHA-256 is what makes any source safe: the tarball is used only if it is
	# the exact file pinned above. No single source is enough: on 2026-11-09
	# our GitHub copy answered 504 for hours during a GitHub incident while
	# GNU's servers served the identical file, the mirror image of October.
	# So the loop tries our copy, then GNU's mirror redirector, then ftp.gnu.org.
	gettext_ok=0
	for gettext_url in https://github.com/NoMercy-CI-Mirrors/sources/releases/download/gettext-1.0/gettext-1.0.tar.gz \
		https://ftpmirror.gnu.org/gettext/gettext-1.0.tar.gz \
		https://ftp.gnu.org/gnu/gettext/gettext-1.0.tar.gz; do
		rm -f gettext-1.0.tar.gz
		if wget -q -T 60 -t 2 -O gettext-1.0.tar.gz "${gettext_url}" \
			&& echo "85d99b79c981a404874c02e0342176cf75c7698e2b51fe41031cf6526d974f1a  gettext-1.0.tar.gz" | sha256sum -c - >/dev/null 2>&1; then
			log "gettext: fetched and verified from ${gettext_url}"
			gettext_ok=1
			break
		fi
		log "gettext: ${gettext_url} failed, or did not match the pinned SHA-256"
	done
	if [ "${gettext_ok}" -ne 1 ]; then
		log "gettext: no source served the pinned gettext-1.0.tar.gz"
		exit 1
	fi
	tar -xzf gettext-1.0.tar.gz && rm gettext-1.0.tar.gz && mv gettext-1.0 gettext
	cd gettext

	./autogen.sh --prefix=${PREFIX} \
	--enable-static \
	--disable-shared \
	--with-libiconv-prefix=${PREFIX} \
	--host=${CROSS_PREFIX%-}
	
	./configure --prefix=${PREFIX} \
	--enable-static \
	--disable-shared \
	--with-libiconv-prefix=${PREFIX} \
	--host=${CROSS_PREFIX%-} 2>&1 | log
	if [ ${PIPESTATUS[0]} -ne 0 ]; then
		log "gettext configure failed"
		exit 1
	fi

	make -j$(nproc) 2>&1 | log -a
	if [ ${PIPESTATUS[0]} -ne 0 ]; then
		log "gettext build failed"
		exit 1
	fi
	
	make install 2>&1 | log -a
	if [ ${PIPESTATUS[0]} -ne 0 ]; then
		log "gettext install failed"
		exit 1
	fi

	rm -rf /build/gettext
	#endregion

	#region expat (XML backend for cairo's bundled fontconfig fallback)
	# When cairo can't resolve the system fontconfig via pkg-config it downloads
	# and builds its own fontconfig subproject, which #include <expat.h>. expat is
	# not built anywhere else in the Windows pipeline, so provide it here, before
	# cairo, so the subproject both compiles and links it.
	cd /build
	fetch-pinned expat.tar.gz b3e3fcbb629e4d357a9cc0af5b146b85959bcf1cefe87e529d2c0a9234be737f \
		https://github.com/NoMercy-CI-Mirrors/sources/releases/download/expat-2.11.0/expat-2.11.0.tar.gz \
		https://github.com/libexpat/libexpat/releases/download/R_2_11_0/expat-2.11.0.tar.gz || exit 1
	tar -xzf expat.tar.gz && rm expat.tar.gz && mv expat-2.11.0 expat
	cd expat
	# CVE-2026-137992: the fix is on expat's master and in no release (2.11.0
	# is the newest). The patch is in the paths of upstream's repository, one
	# level above this tarball, hence -p2. It must apply, and the fix must be
	# in the tree afterwards.
	patch -p2 --fuzz=0 --forward </scripts/includes/expat-attlist-duplicate-detection.patch \
		|| { log "Error: expat-attlist-duplicate-detection.patch does not apply to expat 2.11.0"; exit 1; }
	# The fix takes the duplicate check out of an "if (value || isId)": the
	# guard must be gone and the check must stand at the function's own depth.
	if [[ $(grep -c 'if (value || isId) {' lib/xmlparse.c) -ne 0 || $(grep -c '^  NAMED \*const nameFound$' lib/xmlparse.c) -ne 1 ]]; then
		log "Error: the duplicate check (CVE-2026-137992) is not in expat lib/xmlparse.c after applying the patch"
		exit 1
	fi
	# CVE-2026-141595 and CVE-2026-141596: both fixes were merged into expat's
	# master on 2026-12-02 and are in no release. Same rule, in this order
	# (each is the upstream change on top of the one before it).
	patch -p2 --fuzz=0 --forward </scripts/includes/expat-valueless-default-attributes.patch \
		|| { log "Error: expat-valueless-default-attributes.patch does not apply to expat 2.11.0"; exit 1; }
	if [[ $(grep -c 'storeAtts can skip valueless declarations' lib/xmlparse.c) -ne 1 ]]; then
		log "Error: the valueless-attribute index (CVE-2026-141595) is not in expat lib/xmlparse.c after applying the patch"
		exit 1
	fi
	patch -p2 --fuzz=0 --forward </scripts/includes/expat-cdata-entity-suspend.patch \
		|| { log "Error: expat-cdata-entity-suspend.patch does not apply to expat 2.11.0"; exit 1; }
	if [[ $(grep -c 'if (start) { // i.e. CDATA end reached' lib/xmlparse.c) -ne 1 ]]; then
		log "Error: the CDATA suspension fix (CVE-2026-141596) is not in expat lib/xmlparse.c after applying the patch"
		exit 1
	fi

	./configure --prefix=${PREFIX} \
		--host=${CROSS_PREFIX%-} \
		--enable-static \
		--disable-shared \
		--without-docbook \
		--without-examples \
		--without-tests 2>&1 | log
	if [ ${PIPESTATUS[0]} -ne 0 ]; then
		log "expat configure failed"
		exit 1
	fi

	make -j$(nproc) 2>&1 | log -a
	if [ ${PIPESTATUS[0]} -ne 0 ]; then
		log "expat build failed"
		exit 1
	fi

	make install 2>&1 | log -a
	if [ ! -f "${PREFIX}/lib/pkgconfig/expat.pc" ]; then
		log "expat install failed"
		exit 1
	fi

	rm -rf /build/expat
	#endregion
fi

#region pixman (required by cairo)
cd /build

# Download pixman source code
if [ ! -d "/build/pixman" ]; then
	echo "Downloading pixman..."
	fetch-source pixman-${LIBPIXMAN_VERSION} a69fe612f71e1d1af2d87b04b09a3ff4490706ec7e67e69bbef6b8f7baf45877 pixman || exit 1
fi

cd /build/pixman

# Configure with meson
meson setup build --prefix=${PREFIX} \
	--buildtype=release \
	--default-library=static \
	--cross-file="/build/cross_file.txt" \
	-Dtests=disabled \
	-Ddemos=disabled \
	-Dgtk=disabled 2>&1 | log

if [ ${PIPESTATUS[0]} -ne 0 ]; then
	log "pixman configure failed"
	exit 1
fi

ninja -j$(nproc) -C build 2>&1 | log -a

if [ ${PIPESTATUS[0]} -ne 0 ]; then
	log "pixman build failed"
	exit 1
fi

ninja -C build install >/dev/null 2>&1

if [ ! -f "${PREFIX}/lib/pkgconfig/pixman-1.pc" ]; then
	log "pixman install failed"
	exit 1
fi

sed -i 's/-lgcc_s//g' ${PREFIX}/lib/pkgconfig/pixman-1.pc
sed -i 's/-lgcc//g' ${PREFIX}/lib/pkgconfig/pixman-1.pc

rm -rf /build/pixman
#endregion

#region libffi (glib's closures and callbacks)
# From its release tarball into the prefix, and not from glib's own wrap: that
# wrap is libffi 3.5.2 (the meson wrap database stops at 3.8.0), and 3.8.1 to
# 3.8.3 fix argument passing on x86-64 and aarch64 among others (the 3.8.2
# and 3.8.3 notes list GHSA advisories for both). glib finds this one through
# pkg-config; the check after glib's configure makes sure it did.
cd /build
rm -rf libffi
fetch-pinned libffi.tar.gz ec4eced49619165c5a18a66b00a0a501250e74eb1b0e7b6547c8beabf95a98e2 \
	https://github.com/NoMercy-CI-Mirrors/sources/releases/download/libffi-${LIBFFI_VERSION}/libffi-${LIBFFI_VERSION}.tar.gz \
	https://github.com/libffi/libffi/releases/download/v${LIBFFI_VERSION}/libffi-${LIBFFI_VERSION}.tar.gz || exit 1
tar -xzf libffi.tar.gz && rm libffi.tar.gz && mv libffi-${LIBFFI_VERSION} libffi
cd libffi

./configure --prefix=${PREFIX} \
	--host=${CROSS_PREFIX%-} \
	--enable-static \
	--disable-shared \
	--disable-docs \
	--disable-multi-os-directory 2>&1 | log

if [ ${PIPESTATUS[0]} -ne 0 ]; then
	log "libffi configure failed"
	exit 1
fi

make -j$(nproc) 2>&1 | log -a

if [ ${PIPESTATUS[0]} -ne 0 ]; then
	log "libffi build failed"
	exit 1
fi

make install >/dev/null 2>&1

if [ ! -f "${PREFIX}/lib/pkgconfig/libffi.pc" ] || [ ! -f "${PREFIX}/lib/libffi.a" ]; then
	log "libffi install failed (no libffi.pc or libffi.a under ${PREFIX}/lib)"
	exit 1
fi

rm -rf /build/libffi
#endregion

#region glib (required by most GTK/GNOME libraries)
cd /build

# Download glib
if [ ! -d "/build/glib" ]; then
	echo "Downloading glib..."
	fetch-source glib-${LIBGLIB_VERSION} 80e79c7104bc00bc615c06978134891ac24fd6be6cc6c655639794afc7d3ecaf /build/glib || exit 1
	# The source holds the gvdb subproject at the revision glib's gvdb.wrap
	# names (meson wrap-git fails inside Docker, so it was cloned here before).
	if [ ! -f "/build/glib/subprojects/gvdb/meson.build" ]; then
		log "glib ${LIBGLIB_VERSION}: subprojects/gvdb is missing from the source"
		exit 1
	fi
fi

cd /build/glib

# glib 2.87+ takes three WinRT headers from the toolchain, which the
# windows-x86_64 mingw-w64 (11.0.1) does not have. Where the compiler cannot
# find them, glib's own definitions come back (the patch file says why that is
# safe); where it can (windows-aarch64's llvm-mingw), glib is built as it is.
if [[ ${TARGET_OS} == "windows" ]] \
	&& ! echo '#include <windows.applicationmodel.core.h>' | ${CC} -x c -E - >/dev/null 2>&1; then
	if ! git apply /scripts/includes/glib-win32-own-winrt-definitions.patch; then
		log "glib ${LIBGLIB_VERSION}: glib-win32-own-winrt-definitions.patch does not apply"
		exit 1
	fi
	if [ ! -f gio/gwin32api-package.h ] || grep -q 'windows.applicationmodel.core.h' gio/gwin32packageparser.c; then
		log "glib ${LIBGLIB_VERSION}: the WinRT revert did not take (gwin32api-package.h missing or the system header still included)"
		exit 1
	fi
	log "glib ${LIBGLIB_VERSION}: this toolchain has no WinRT headers, glib's own definitions restored"
fi

# CVE-2026-140063 (GDBus): the fix is on glib's main branch and in no stable
# release. The patch must apply, and the fix must be in the tree afterwards.
# A tree that already has it is left alone.
if [[ $(grep -c 'g_try_realloc (worker->read_buffer, allocated_size)' gio/gdbusprivate.c) -ne 1 ]] \
	&& ! git apply /scripts/includes/glib-gdbus-read-buffer.patch; then
	log "glib ${LIBGLIB_VERSION}: glib-gdbus-read-buffer.patch does not apply"
	exit 1
fi
if [[ $(grep -c 'g_try_realloc (worker->read_buffer, allocated_size)' gio/gdbusprivate.c) -ne 1 ]]; then
	log "glib ${LIBGLIB_VERSION}: the GDBus read-buffer fix (CVE-2026-140063) is not in gio/gdbusprivate.c after applying the patch"
	exit 1
fi

# CVE-2026-86469 (g_file_replace with G_FILE_CREATE_REPLACE_DESTINATION): the
# fix is on glib's main branch since 2026-11-30 and in no release. Same rule.
if [[ $(grep -c 'g_assert (!replace_destination_set);' gio/glocalfileoutputstream.c) -ne 1 ]] \
	&& ! git apply /scripts/includes/glib-replace-destination-overwrite.patch; then
	log "glib ${LIBGLIB_VERSION}: glib-replace-destination-overwrite.patch does not apply"
	exit 1
fi
if [[ $(grep -c 'g_assert (!replace_destination_set);' gio/glocalfileoutputstream.c) -ne 1 ]]; then
	log "glib ${LIBGLIB_VERSION}: the replace-destination fix (CVE-2026-86469) is not in gio/glocalfileoutputstream.c after applying the patch"
	exit 1
fi

rm -rf build
# Configure with meson
cp /build/cross_file.txt /build/glib/cross_file.txt

if [[ ${TARGET_OS} == "windows" ]]; then
	{
		echo ""
		echo "[properties]"
		echo "c_args = ['-I${PREFIX}/include']"
		echo "cpp_args = ['-I${PREFIX}/include']"
		echo ""
		echo "[built-in options]"
		echo "c_args = ['-I${PREFIX}/include']"
		echo "cpp_args = ['-I${PREFIX}/include']"
		echo "c_link_args = ['-L${PREFIX}/lib', '-lpthread', '-lbcrypt', '-lws2_32', '-lintl', '-liconv']"
		echo "cpp_link_args = ['-L${PREFIX}/lib', '-lpthread', '-lbcrypt', '-lws2_32', '-lintl', '-liconv']"
	} >>/build/glib/cross_file.txt
	
	# glib asserts that libintl is its own proxy-libintl subproject; the gettext
	# built above is a real one, so the assert goes. By its text, not by its line:
	# a line number is another line in the next glib, and that edit would not
	# fail, it would comment out something else.
	intl_assert="^  assert(libintl.type_name() == 'internal')\$"
	if [ "$(grep -c "${intl_assert}" ./meson.build)" != 1 ]; then
		log "glib ${LIBGLIB_VERSION}: the libintl assert is not in meson.build exactly once; check the edit below"
		exit 1
	fi
	sed -i "/${intl_assert}/s/^/# /" ./meson.build

	if [ ! -d "./subprojects" ]; then
		mkdir ./subprojects
	fi
	if [ ! -f "./subprojects/proxy-libintl.wrap" ]; then
		touch ./subprojects/proxy-libintl.wrap
		{
			echo "[wrap-git]"
			echo "url = https://github.com/frida/proxy-libintl.git"
			# A commit, not `head`. `head` took whatever the default branch held at
			# build time. With depth = 1 meson fetches this exact commit shallowly,
			# which GitHub permits and which was checked to resolve. This is the commit
			# that was head on 2026-10-04.
			echo "revision = 33934de09af6a6627eb44e310a8079df009abdbb"
			echo "depth = 1"
		}>./subprojects/proxy-libintl.wrap
	fi
fi

# Set PKG_CONFIG_PATH to ensure libintl is found
export PKG_CONFIG_PATH="${PREFIX}/lib/pkgconfig:${PKG_CONFIG_PATH}"

meson setup build --prefix=${PREFIX} \
	--buildtype=release \
	--default-library=static \
	-Dtests=false \
	-Dintrospection=disabled \
	-Dlibmount=disabled \
	-Dselinux=disabled \
	-Dnls=enabled \
	--force-fallback-for=proxy-libintl \
	--cross-file="/build/glib/cross_file.txt" 2>&1 | log

if [ ${PIPESTATUS[0]} -ne 0 ]; then
	log "$(cat /build/glib/build/meson-logs/meson-log.txt | tail -50)"
	log "glib configure failed"
	exit 1
fi
# zlib and pcre2 must be the ones in the prefix (zlib 1.4 from 03-zlib.sh,
# pcre2 from above). Until 2026-11 this step ran with --wrap-mode=forcefallback,
# which built glib's own wraps instead: zlib 1.3.1 and pcre2 10.44 shipped in
# the Windows and Linux x64 binaries whatever the pins said. A wrap meson falls
# back to leaves its directory under subprojects/; there must be none.
for wrapped in zlib pcre2 libffi; do
	if ls -d ./subprojects/${wrapped}-* >/dev/null 2>&1; then
		log "glib took its own ${wrapped} wrap ($(ls -d ./subprojects/${wrapped}-* | tr '\n' ' ')) instead of the prefix's"
		exit 1
	fi
done

ninja -j$(nproc) -C build 2>&1 | log -a

if [ ${PIPESTATUS[0]} -ne 0 ]; then
	log "glib build failed"
	exit 1
fi

ninja -C build install >/dev/null 2>&1

if [ ! -f "${PREFIX}/lib/pkgconfig/glib-2.0.pc" ]; then
	log "glib install failed"
	exit 1
fi

for pc in glib-2.0.pc gio-2.0.pc gobject-2.0.pc gmodule-2.0.pc; do
	if [ -f "${PREFIX}/lib/pkgconfig/${pc}" ]; then
		sed -i 's/-lgcc_s//g' ${PREFIX}/lib/pkgconfig/${pc}
		sed -i 's/-lgcc//g' ${PREFIX}/lib/pkgconfig/${pc}
	fi
done

rm -rf /build/glib
#endregion

#region cairo (required by pango and librsvg)
cd /build

if [ ! -d "/build/cairo" ]; then
	echo "Downloading cairo..." > /ffmpeg_build.log
	fetch-source cairo-${LIBCAIRO_VERSION} 743eb4baad847e4590c87c904f105e7102bc27379aaea1f8d3f70f2572bff38d cairo || exit 1
fi

cd /build/cairo

if [[ ${TARGET_OS} == "windows" ]]; then
	# Drop cairo's csi-replay/csi-exec/csi-trace helper programs. They are dev
	# tools (install:false, unused downstream) but a full `ninja` still builds
	# them, and they link the whole static stack as a final executable. cairo
	# resolves fontconfig via pkg-config WITHOUT its Libs.private, so fontconfig's
	# libxml2 symbols (xmlParseChunk, xmlSAX2GetLineNumber, ...) are never on
	# their link line and the link fails. libcairo.a itself links fine.
	python3 - <<'PYEOF'
import re
p = "util/cairo-script/meson.build"
s = open(p, encoding="utf-8").read()
patterns = [
    r"\ncsi_replay_exe = executable\(.*?\n\)\n",
    r"\ncsi_exec_exe = executable\(.*?\n\)\n",
    r"\nif feature_conf\.get\('CAIRO_HAS_SCRIPT_SURFACE'.*?\nendif\n",
]
for pat in patterns:
    s, n = re.subn(pat, "\n", s, flags=re.S)
    assert n == 1, "cairo-script meson.build: pattern not matched: %s" % pat
open(p, "w", encoding="utf-8").write(s)
PYEOF
	if [ $? -ne 0 ]; then
		log "cairo csi helper removal patch failed"
		exit 1
	fi
fi

CAIRO_EXTRA_FLAGS="-Dxlib=disabled -Dxcb=disabled -Dgtk_doc=false -Dglib=enabled"

cp /build/cross_file.txt /build/cairo/cross_file.txt
{
	echo ""
	echo "[built-in options]"
	if [[ ${TARGET_OS} == "windows" ]]; then
		echo "c_args = ['-DCAIRO_WIN32_STATIC_BUILD=1']"
		echo "cpp_args = ['-DCAIRO_WIN32_STATIC_BUILD=1']"
		# Search path only — do NOT list -l<lib> deps here. Meson applies these link
		# args to every probe, including cc.find_library('gdi32') in cairo's mandatory
		# win32 backend; one unmet transitive symbol from a bumped freetype/fontconfig/
		# xml2 makes that probe fail as the misleading "gdi32 not found". Cairo's real
		# deps are resolved via pkg-config.
		echo "c_link_args = ['-L${PREFIX}/lib']"
		echo "cpp_link_args = ['-L${PREFIX}/lib']"
	elif [[ ${TARGET_OS} == "linux" ]]; then
		echo "c_link_args = ['-L${PREFIX}/lib', '-lglib-2.0', '-lgobject-2.0', '-lfontconfig', '-lfreetype', '-lpixman-1', '-lxml2', '-liconv']"
		echo "cpp_link_args = ['-L${PREFIX}/lib', '-lglib-2.0', '-lgobject-2.0', '-lfontconfig', '-lfreetype', '-lpixman-1', '-lxml2', '-liconv']"
	fi
} >>/build/cairo/cross_file.txt

echo "Configuring cairo..." > /ffmpeg_build.log

meson setup build --prefix=${PREFIX} \
	--buildtype=release \
	--default-library=static \
	-Dtests=disabled \
	-Dzlib=enabled \
	-Dpng=enabled \
	-Dfreetype=enabled \
	-Dfontconfig=enabled \
	${CAIRO_EXTRA_FLAGS} \
	--cross-file="/build/cairo/cross_file.txt" 2>&1 | log -a

if [ ${PIPESTATUS[0]} -ne 0 ]; then
	log "$(tail -n 60 /build/cairo/build/meson-logs/meson-log.txt 2>/dev/null)"
	log -a "cairo configure failed"
	exit 1
fi

echo "Compiling cairo..." > /ffmpeg_build.log

ninja -j$(nproc) -C build 2>&1 | log -a

if [ ${PIPESTATUS[0]} -ne 0 ]; then
	log "cairo build failed"
	exit 1
fi

echo "Installing cairo..." > /ffmpeg_build.log

ninja -C build install 2>&1 | log -a

if [ ${PIPESTATUS[0]} -ne 0 ] || [ ! -f "${PREFIX}/lib/pkgconfig/cairo.pc" ]; then
	log "cairo install failed"
	exit 1
fi

sed -i 's/-lgcc_s//g' ${PREFIX}/lib/pkgconfig/cairo.pc
sed -i 's/-lgcc//g' ${PREFIX}/lib/pkgconfig/cairo.pc

rm -rf /build/cairo
#endregion

#region gdk-pixbuf (required by librsvg for image handling)
if [[ ${TARGET_OS} != "darwin" ]]; then
	cd /build

	if [ ! -d "/build/gdk-pixbuf" ]; then
		echo "Downloading gdk-pixbuf..."
		fetch-source gdk-pixbuf-${LIBGDKPIXBUF_VERSION} 4000b5ddda59711b452a7ebc00e085783292571b4fc11376d96f207c1cb9afc2 gdk-pixbuf || exit 1
	fi

	cd /build/gdk-pixbuf

	CROSS_FILE_PATH="/build/cross_file.txt"
	if [[ ${TARGET_OS} == "windows" ]]; then
		cp /build/cross_file.txt /build/gdk-pixbuf/cross_file.txt
		sed -i "/\[binaries\]/a glib-compile-resources = '${PREFIX}/bin/glib-compile-resources'" /build/gdk-pixbuf/cross_file.txt
		CROSS_FILE_PATH="/build/gdk-pixbuf/cross_file.txt"
	fi

	meson setup build --prefix=${PREFIX} \
		--buildtype=release \
		--default-library=static \
		--cross-file="${CROSS_FILE_PATH}" \
		-Dpng=enabled \
		-Djpeg=enabled \
		-Dtiff=enabled \
		-Dintrospection=disabled \
		-Dman=false \
		-Ddocumentation=false \
		-Dgio_sniffing=false \
		-Dglycin=disabled \
		-Dtests=false \
		-Dinstalled_tests=false 2>&1 | log

	if [ ${PIPESTATUS[0]} -ne 0 ]; then
		log "gdk-pixbuf configure failed"
		exit 1
	fi

	ninja -j$(nproc) -C build 2>&1 | log -a

	if [ ${PIPESTATUS[0]} -ne 0 ]; then
		log "gdk-pixbuf build failed"
		exit 1
	fi

	ninja -C build install >/dev/null 2>&1

	if [ ! -f "${PREFIX}/lib/pkgconfig/gdk-pixbuf-2.0.pc" ]; then
		log "gdk-pixbuf install failed"
		exit 1
	fi

	sed -i 's/-lgcc_s//g' ${PREFIX}/lib/pkgconfig/gdk-pixbuf-2.0.pc
	sed -i 's/-lgcc//g' ${PREFIX}/lib/pkgconfig/gdk-pixbuf-2.0.pc

	rm -rf /build/gdk-pixbuf
fi
#endregion

#region pango (required by librsvg for text rendering)
cd /build

if [ ! -d "/build/pango" ]; then
	echo "Downloading pango..."
	fetch-source pango-${LIBPANGO_VERSION} 9e08bfad6333ecad3e33fc07a606e05052f3ffd854350bbb3e5bd4559be7a4d6 pango || exit 1
fi

cd /build/pango
PANGO_EXTRA_FLAGS=""
cp /build/cross_file.txt /build/pango/cross_file.txt
{
	if [[ ${TARGET_OS} == "windows" ]]; then
		echo ""
		echo "[built-in options]"
		echo "c_args = ['-DCAIRO_WIN32_STATIC_BUILD=1']"
		echo "cpp_args = ['-DCAIRO_WIN32_STATIC_BUILD=1']"
		echo "c_link_args = ['-L${PREFIX}/lib', '-lcairo', '-lpixman-1', '-lfontconfig', '-lfreetype', '-lpng', '-lz', '-lharfbuzz', '-lfribidi', '-lglib-2.0', '-lgobject-2.0', '-lgio-2.0', '-lxml2', '-liconv', '-lbcrypt', '-lws2_32']"
		echo "cpp_link_args = ['-L${PREFIX}/lib', '-lcairo', '-lpixman-1', '-lfontconfig', '-lfreetype', '-lpng', '-lz', '-lharfbuzz', '-lfribidi', '-lglib-2.0', '-lgobject-2.0', '-lgio-2.0', '-lxml2', '-liconv', '-lbcrypt', '-lws2_32']"
	else
		echo ""
		echo "[built-in options]"
		echo "c_link_args = ['-L${PREFIX}/lib', '-lcairo', '-lfontconfig', '-lfreetype', '-lharfbuzz', '-lfribidi', '-lpixman-1', '-lglib-2.0', '-lgobject-2.0', '-lgio-2.0', '-lxml2', '-liconv']"
		echo "cpp_link_args = ['-L${PREFIX}/lib', '-lcairo', '-lfontconfig', '-lfreetype', '-lharfbuzz', '-lfribidi', '-lpixman-1', '-lglib-2.0', '-lgobject-2.0', '-lgio-2.0', '-lxml2', '-liconv']"
	fi
} >>/build/pango/cross_file.txt

meson setup build --prefix=${PREFIX} \
	--buildtype=release \
	--default-library=static \
	--cross-file="/build/pango/cross_file.txt" \
	-Dintrospection=disabled \
	-Ddocumentation=false \
	-Dbuild-testsuite=false \
	-Dbuild-examples=false \
	-Dman-pages=false \
	${PANGO_EXTRA_FLAGS} 2>&1 | log

if [ ${PIPESTATUS[0]} -ne 0 ]; then
	log "pango configure failed"
	exit 1
fi

ninja -j$(nproc) -C build 2>&1 | log -a

if [ ${PIPESTATUS[0]} -ne 0 ]; then
	log "pango build failed"
	exit 1
fi

ninja -C build install >/dev/null 2>&1

if [ ! -f "${PREFIX}/lib/pkgconfig/pango.pc" ]; then
	log "pango install failed"
	exit 1
fi

for pc in pango.pc pangocairo.pc pangoft2.pc; do
	if [ -f "${PREFIX}/lib/pkgconfig/${pc}" ]; then
		sed -i 's/-lgcc_s//g' ${PREFIX}/lib/pkgconfig/${pc}
		sed -i 's/-lgcc//g' ${PREFIX}/lib/pkgconfig/${pc}
	fi
	if [ "${pc}" == "pango.pc" ] && [ ! -f "${PREFIX}/lib/pkgconfig/${pc}" ]; then
		echo "missing pango.pc">> /ffmpeg_build.log
		exit 1
	fi
	if [ "${pc}" == "pangocairo.pc" ] && [ ! -f "${PREFIX}/lib/pkgconfig/${pc}" ]; then
		echo "missing pangocairo.pc">> /ffmpeg_build.log
		exit 1
	fi
done

rm -rf /build/pango
#endregion

#region librsvg (main library for SVG rendering)
cd /build

if [ ! -d "/build/librsvg" ]; then
	echo "Downloading librsvg..."
	fetch-source librsvg-${LIBRSVG_VERSION} 473d57d9d42ba691cfafe7e1b2562569de2b6014854dab2ffb94fd8e4aaf421e librsvg || exit 1
fi

cd /build/librsvg

# One crate in librsvg 2.63.4's Cargo.lock that ends up in the static library
# has an advisory with a fixed release: url 2.5.8 (RUSTSEC-2026-0592, fixed
# in 2.5.9). It is semver-compatible, so move only that crate in the lock
# file (form_urlencoded follows it, 1.2.2 to 1.2.3) and check that it took.
# FFmpeg does not reach the affected Url::origin(): it is on the
# rsvg_handle_new_from_file path, and FFmpeg calls rsvg_handle_new_from_data.
if ! cargo update -p url --precise 2.5.9 >>/ffmpeg_build.log 2>&1; then
	echo "librsvg: cargo update -p url --precise 2.5.9 failed" >>/ffmpeg_build.log
	exit 1
fi
if ! grep -A1 '^name = "url"$' Cargo.lock | grep -q '^version = "2.5.9"$'; then
	echo "librsvg: Cargo.lock does not have url 2.5.9 after cargo update" >>/ffmpeg_build.log
	exit 1
fi

# Install Rust target for cross-compilation if needed
if [[ "${ARCH}" == "aarch64" && "${TARGET_OS}" == "linux" ]]; then
	rustup target add aarch64-unknown-linux-gnu >/dev/null 2>&1
elif [[ "${ARCH}" == "x86_64" && "${TARGET_OS}" == "windows" ]]; then
	rustup target add x86_64-pc-windows-gnu >/dev/null 2>&1
elif [[ "${ARCH}" == "arm64" && "${TARGET_OS}" == "darwin" ]]; then
	rustup target add aarch64-apple-darwin >/dev/null 2>&1
elif [[ "${ARCH}" == "x86_64" && "${TARGET_OS}" == "darwin" ]]; then
	rustup target add x86_64-apple-darwin >/dev/null 2>&1
fi

# Set up Rust environment for cross-compilation
LIBRSVG_RUST_TARGET="x86_64-unknown-linux-gnu"
if [[ "${ARCH}" == "aarch64" && "${TARGET_OS}" == "linux" ]]; then
	LIBRSVG_RUST_TARGET="aarch64-unknown-linux-gnu"
	export CARGO_TARGET_AARCH64_UNKNOWN_LINUX_GNU_LINKER=${CC}
elif [[ "${ARCH}" == "x86_64" && "${TARGET_OS}" == "windows" ]]; then
	LIBRSVG_RUST_TARGET="x86_64-pc-windows-gnu"
	export CARGO_TARGET_X86_64_PC_WINDOWS_GNU_LINKER=${CC}
elif [[ "${ARCH}" == "arm64" && "${TARGET_OS}" == "darwin" ]]; then
	LIBRSVG_RUST_TARGET="aarch64-apple-darwin"
	export CARGO_TARGET_AARCH64_APPLE_DARWIN_LINKER=${CC}
elif [[ "${ARCH}" == "x86_64" && "${TARGET_OS}" == "darwin" ]]; then
	LIBRSVG_RUST_TARGET="x86_64-apple-darwin"
	export CARGO_TARGET_X86_64_APPLE_DARWIN_LINKER=${CC}
fi

if [[ ${TARGET_OS} == "darwin" ]]; then
	export CARGO_BUILD_TARGET=${LIBRSVG_RUST_TARGET}
fi

# Update meson cross file with Rust information
cp /build/cross_file.txt /build/librsvg/cross_file.txt

LIBRSVG_EXTRA_FLAGS=""
OLD_LDFLAGS="${LDFLAGS}"
OLD_RUSTFLAGS="${RUSTFLAGS}"

{
	echo ""
	echo "[properties]"
	echo "rust_target = '${LIBRSVG_RUST_TARGET}'"
} >>/build/librsvg/cross_file.txt

# -Drsvg-convert=disabled: the rsvg-convert program is not shipped, only the
# library is. With librsvg 2.63.4 on glib 2.90 its link fails on Windows (the
# static glib objects end up after advapi32 and shell32 on cargo's link line).
# FFmpeg's own link takes those libraries from the pkg-config files.
meson setup build --prefix=${PREFIX} \
	--buildtype=release \
	--default-library=static \
	--cross-file="/build/librsvg/cross_file.txt" \
	-Dintrospection=disabled \
	-Dtests=false \
	-Dpixbuf=enabled \
	-Ddocs=disabled \
	-Dvala=disabled \
	-Drsvg-convert=disabled \
	${LIBRSVG_EXTRA_FLAGS} \
	-Dtests=false 2>&1 | log

if [ ${PIPESTATUS[0]} -ne 0 ]; then
	LDFLAGS="${OLD_LDFLAGS}"
	RUSTFLAGS="${OLD_RUSTFLAGS}"
	log "librsvg configure failed"
	exit 1
fi

ninja -j$(nproc) -C build 2>&1 | log -a

if [ ${PIPESTATUS[0]} -ne 0 ]; then
	LDFLAGS="${OLD_LDFLAGS}"
	RUSTFLAGS="${OLD_RUSTFLAGS}"
	log "librsvg build failed"
	exit 1
fi

ninja -C build install >/dev/null 2>&1

if [ ! -f "${PREFIX}/lib/pkgconfig/librsvg-2.0.pc" ]; then
	LDFLAGS="${OLD_LDFLAGS}"
	RUSTFLAGS="${OLD_RUSTFLAGS}"
	log "librsvg install failed"
	exit 1
fi

LDFLAGS="${OLD_LDFLAGS}"
RUSTFLAGS="${OLD_RUSTFLAGS}"

sed -i 's/-lgcc_s//g' ${PREFIX}/lib/pkgconfig/librsvg-2.0.pc
sed -i 's/-lgcc//g' ${PREFIX}/lib/pkgconfig/librsvg-2.0.pc

if [[ ${TARGET_OS} == "windows" ]]; then
	if ! grep -q "Libs.private:" ${PREFIX}/lib/pkgconfig/librsvg-2.0.pc; then
		echo "Libs.private: -lstdc++ -lws2_32 -lbcrypt -luserenv -lkernel32" >>${PREFIX}/lib/pkgconfig/librsvg-2.0.pc
	fi
else
	if ! grep -q "Libs.private:" ${PREFIX}/lib/pkgconfig/librsvg-2.0.pc; then
		echo "Libs.private: -lstdc++ -lm" >>${PREFIX}/lib/pkgconfig/librsvg-2.0.pc
	fi
fi

rm -rf /build/librsvg
#endregion

#region Add librsvg to FFmpeg configuration
add_enable "--enable-librsvg"
# This flag reaches the whole ffmpeg link, so it can hide a real clash
# between any two libraries. The October 2026 audit (AUD-9127) asked
# whether it could go. Measured on linux-x86_64 by linking ffmpeg without
# it, and it cannot, for two separate reasons:
#
#  1. librsvg-2.a carries proxy-libintl, which defines _nl_msg_cat_cntr;
#     glibc's libc.a defines it too. FFmpeg's configure then fails its
#     librsvg link test ("librsvg-2.0 not found"), and the build stops.
#  2. With that one symbol made weak, configure passes, but the real link
#     of ffmpeg, ffprobe and ffplay fails with 744 multiple definitions,
#     all Rust std (std::panicking, __rustc::__rdl_alloc, std::thread...):
#     librav1e.a and librsvg-2.a are both Rust staticlibs, and each one
#     ships its own copy of the Rust standard library.
#
# The linker keeps the first copy of each. That is safe only because both
# Rust libraries are built by the same rustc in the same image, so their
# std copies are identical. Building one of them with a different Rust
# toolchain would make this flag mix two different std versions.
# Removing the flag needs the Rust libraries linked as one staticlib, which
# is a build restructure, not a flag change.
add_ldflag "-Wl,--allow-multiple-definition"
#endregion

log "librsvg build completed successfully"

exit 0
