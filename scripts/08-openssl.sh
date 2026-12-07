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

# The security and memory fixes OpenSSL's 4.0 branch has gained after the
# 4.0.4 tag (they will be 4.0.5; none has a CVE id). Each patch file has the
# details. A patch must apply, and its fix must be in the tree afterwards:
#
#   b8dc0beffe  a read past the input in the ARMv8 AES-CBC-HMAC-SHA512 code
#   8bd1118eb0  a server used a freed SSL_CTX after a callback replaced it
#   89f47a5268  a server built with ECH overwrote the TLS 1.2 downgrade
#               sentinel of its ServerHello
#   23f87f6395  a URI subjectAltName with an embedded NUL passed the name
#               constraint check as a shorter name
#
# Not taken: the two commits that move the perlasm constants of the Windows
# builds to read-only data (hardening, no fault in use), the QUIC fixes
# (FFmpeg uses no QUIC) and a leak in PKCS#7.
#
# openssl_fix <patch file> <file it changes> <line only the fixed file has>
openssl_fix() {
    git apply "/scripts/includes/$1" \
        || { log "Error: $1 does not apply to OpenSSL ${openssl_version}"; exit 1; }
    if [[ $(grep -cF -- "$3" "$2") -ne 1 ]]; then
        log "Error: $2 does not have the fix after applying $1"
        exit 1
    fi
}
openssl_fix openssl-aes-sha512-armv8-epilog.patch crypto/aes/asm/aes-sha512-armv8.pl \
    'no aes block left: do not read past the input'
openssl_fix openssl-ssl-ctx-after-callbacks.patch ssl/statem/extensions.c \
    'The callback may have called SSL_set_SSL_CTX(), which can free the'
openssl_fix openssl-ech-downgrade-sentinel.patch ssl/statem/statem_srvr.c \
    'the last 8 bytes of the server random may hold the downgrade'
openssl_fix openssl-nc-uri-embedded-nul.patch crypto/x509/v3_ncons.c \
    'OSSL_parse_url() takes a C string: reject embedded NULs'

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
