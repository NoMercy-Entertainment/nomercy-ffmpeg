#!/bin/bash

cd /build/fontconfig

EXTRA_FONTCONFIG_FLAGS="--enable-iconv"

if [[ ${TARGET_OS} == "darwin" ]]; then
	EXTRA_FONTCONFIG_FLAGS="--disable-iconv"
	export ac_cv_va_copy="C99"
	# macOS declares locale_t in <xlocale.h>. Up to 2.18.1 this script added
	# that include to src/fcint.h. 2.18.4 has the include itself, under
	# HAVE_XLOCALE_H, which only its Meson build sets; the autotools build
	# used here does not look for the header. So it is said by hand, after
	# checking that the source has that include and the SDK the header.
	if ! grep -q '^#ifdef HAVE_XLOCALE_H' src/fcint.h; then
		log "fontconfig: src/fcint.h has no HAVE_XLOCALE_H include (was it changed upstream?)"
		exit 1
	fi
	if ! echo '#include <xlocale.h>' | ${CC} -x c -E - >/dev/null 2>&1; then
		log "fontconfig: the macOS SDK has no <xlocale.h>"
		exit 1
	fi
	export CPPFLAGS="${CPPFLAGS} -DHAVE_XLOCALE_H=1"
elif [[ ${TARGET_OS} == "linux" && ${ARCH} == "aarch64" ]]; then
	export ac_cv_va_copy="C99"
elif [[ ${TARGET_OS} == "freebsd" ]]; then
	# cross-compiling: the va_copy configure check is a run-test
	export ac_cv_va_copy="C99"
elif [[ ${TARGET_OS} == "windows" ]]; then
	export ac_cv_va_copy="C99"
	# Up to 2.18.1 this script gave Windows a FcLocaleSetCurrent() of its own:
	# fontconfig formatted numbers through uselocale(), which the Windows C
	# runtime does not have. 2.18.4 has a Windows path of its own: with
	# HAVE__VSNPRINTF_L it formats through _vsnprintf_l() and never calls
	# FcLocaleSetCurrent(). Only its Meson build looks for that function,
	# though; the autotools build used here does not, so it is said by hand,
	# after checking that the source has that path and the toolchain the
	# function.
	if ! grep -q '^#elif HAVE__VSNPRINTF_L' src/fcint.h; then
		log "fontconfig: src/fcint.h has no HAVE__VSNPRINTF_L path (was it removed upstream?)"
		exit 1
	fi
	if ! printf '%s\n' '#include <stdio.h>' '#include <stdarg.h>' '#include <locale.h>' \
		'int f(char *b, const char *fmt, _locale_t l, va_list a) { return _vsnprintf_l(b, 1, fmt, l, a); }' \
		'int main(void) { return 0; }' \
		| ${CC} -x c -Werror=implicit-function-declaration -o /tmp/fc_vsnprintf_l.exe - >/dev/null 2>&1; then
		log "fontconfig: the Windows toolchain (${CC}) has no _vsnprintf_l"
		exit 1
	fi
	rm -f /tmp/fc_vsnprintf_l.exe
	export CPPFLAGS="${CPPFLAGS} -DHAVE__VSNPRINTF_L=1"
fi

./autogen.sh --prefix=${PREFIX} --disable-docs --enable-libxml2 --enable-static --disable-shared \
	--host=${CROSS_PREFIX%-} ${EXTRA_FONTCONFIG_FLAGS}
./configure --prefix=${PREFIX} --disable-docs --enable-libxml2 --enable-static --disable-shared \
	--host=${CROSS_PREFIX%-} ${EXTRA_FONTCONFIG_FLAGS} 2>&1 | log

if [ ${PIPESTATUS[0]} -ne 0 ]; then
	exit 1
fi

# Checked through PIPESTATUS, not `| log -a || exit`. Without pipefail -- and
# nothing here sets it -- a pipeline's status is its LAST command, which is
# log, which is tee, which succeeds. So `make | log -a || { ...; exit 1; }`
# looked guarded and could never fire: a failed build was logged and then
# carried on. PIPESTATUS[0] is the build's own status.
make -j$(nproc) 2>&1 | log -a
if [ ${PIPESTATUS[0]} -ne 0 ]; then
    log -a "fontconfig build failed"
    exit 1
fi
make install 2>&1 | log -a
if [ ${PIPESTATUS[0]} -ne 0 ]; then
    log -a "fontconfig install failed"
    exit 1
fi

# Fix fontconfig.pc to include libxml2 in Libs.private for static linking
if [ -f "${PREFIX}/lib/pkgconfig/fontconfig.pc" ]; then
	# Check if Libs.private line exists
	if grep -q "^Libs.private:" ${PREFIX}/lib/pkgconfig/fontconfig.pc; then
		if ! grep -q "Libs.private:.*-lxml2" ${PREFIX}/lib/pkgconfig/fontconfig.pc; then
			sed -i 's/Libs.private:/Libs.private: -lxml2/' ${PREFIX}/lib/pkgconfig/fontconfig.pc
		fi
	else
		# Add Libs.private line with -lxml2
		echo "Libs.private: -lxml2" >>${PREFIX}/lib/pkgconfig/fontconfig.pc
	fi
else
	log "fontconfig install failed — no .pc"
	exit 1
fi

rm -rf /build/fontconfig

add_enable "--enable-fontconfig"

exit 0
