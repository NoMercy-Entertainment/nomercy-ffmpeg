#!/bin/bash

export OPENSSL_TARGET="linux-x86_64"
if [[ "${ARCH}" == "aarch64" && "${TARGET_OS}" == "linux" ]]; then
    export OPENSSL_TARGET="linux-aarch64"
elif [[ "${ARCH}" == "x86_64" && "${TARGET_OS}" == "windows" ]]; then
    export OPENSSL_TARGET="mingw64"
elif [[ "${ARCH}" == "aarch64" && "${TARGET_OS}" == "windows" ]]; then
    # Without this the default at the top (linux-x86_64) would be used, which
    # silently configures a Linux build with the mingw cross compiler.
    export OPENSSL_TARGET="mingwarm64"
elif [[ "${TARGET_OS}" == "darwin" ]]; then
    export OPENSSL_TARGET="darwin64-${ARCH}-cc"
elif [[ "${TARGET_OS}" == "freebsd" ]]; then
    # linux-x86_64 would compile Linux syscall paths that break against FreeBSD libc
    export OPENSSL_TARGET="BSD-x86_64"
fi

export OLD_CFLAGS=${CFLAGS}
export OLD_CXXFLAGS=${CXXFLAGS}
export CFLAGS="${CFLAGS} -fno-strict-aliasing"
export CXXFLAGS="${CXXFLAGS} -fno-strict-aliasing"
cd /build/openssl

# The one memory fix on OpenSSL's 4.0 branch after the 4.0.4 tag: a read past
# the input in the ARMv8 AES-CBC-HMAC-SHA512 code (the patch file has the
# details). The patch must apply, and the fix must be in the tree afterwards.
git apply /scripts/includes/openssl-aes-sha512-armv8-epilog.patch \
    || { log "Error: openssl-aes-sha512-armv8-epilog.patch does not apply to OpenSSL ${openssl_version}"; exit 1; }
if [[ $(grep -c 'no aes block left: do not read past the input' crypto/aes/asm/aes-sha512-armv8.pl) -ne 1 ]]; then
    log "Error: the read-past-the-input fix is not in crypto/aes/asm/aes-sha512-armv8.pl after applying the patch"
    exit 1
fi

./Configure threads zlib no-shared enable-camellia enable-ec enable-srp --prefix=${PREFIX} ${OPENSSL_TARGET} --libdir=${PREFIX}/lib \
    --cross-compile-prefix='' 2>&1 | log

if [ ${PIPESTATUS[0]} -ne 0 ]; then
    exit 1
fi

sed -i -e "/^CFLAGS=/s|=.*|=${CFLAGS}|" -e "/^LDFLAGS=/s|=[[:space:]]*$|=${LDFLAGS}|" Makefile
make -j$(nproc) build_sw && make install_sw || exit 1
rm -rf /build/openssl
export CFLAGS=${OLD_CFLAGS}
export CXXFLAGS=${OLD_CXXFLAGS}

add_enable "--enable-openssl"

exit 0
