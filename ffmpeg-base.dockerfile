# CUDA stays on the 12.9 line on purpose. The CUDA filters are compiled by
# nvcc into PTX that the user's driver compiles at run time. CUDA 13 cannot
# target Pascal (GTX 10-series) any more and needs driver 580 or newer;
# 12.9 keeps Pascal and driver 575/576, which is what every release so far
# ran on. 12.9.2 carries the same nvcc (12.9.86) as 12.9.1.
FROM nvidia/cuda:12.9.2-devel-ubuntu24.04 AS ffmpeg-base

LABEL maintainer="Phillippe Pelzer"
LABEL version="1.0.0"
LABEL description="Cross-compile FFmpeg for Windows, Linux, Darwin"

ARG DEBUG
ENV DEBUG=${DEBUG}

# Set environment variables
ENV DEBIAN_FRONTEND=noninteractive \
    NVIDIA_VISIBLE_DEVICES=all \
    NVIDIA_DRIVER_CAPABILITIES=compute,utility,video

# ffmpeg_version names the archives (ffmpeg-<version>-<platform>), which every
# download URL depends on: the media server's, the npm client's and CI's. It
# stays the release line. ffmpeg_source_version is the release the binaries
# are built from and is what `ffmpeg -version` reports; a point release
# (9.1.1) changes only this one.
ENV ffmpeg_version=9.1 \
    ffmpeg_source_version=9.1 \
    iconv_version=1.19.1 \
    libxml2_version=2.15 \
    zlib_version=1.4 \
    fftw3_version=3.3.11 \
    freetype_version=2-15-0 \
    fribidi_version=1.0.18 \
    libogg_version=1.3.6 \
    openssl_version=4.0.4 \
    openssl_sha256=88224ea8adb1e1802465e2c9095decc7ab8b44b55b9bcf734745bfc2acfa4cd2 \
    fontconfig_version=2.18.4 \
    libpciaccess_version=0.19 \
    xcbproto_version=1.17.0 \
    xorgproto_version=2026.1 \
    xtranx_version=1.6.0 \
    libxcb_version=1.17.0 \
    libx11_version=1.8.14 \
    libXfixed_version=6.0.2 \
    libdrm_version=2.4.134 \
    harfbuzz_version=15.2.0 \
    vulkan_headers_version=1.4.370 \
    libudfread_version=1.2.0 \
    libvorbis_version=1.3.7 \
    libvmaf_version=3.2.1 \
    avisynth_version=3.7.6 \
    chromaprint_version=1.6.2 \
    libass_version=0.17.5 \
    libva_version=2.24.1 \
    libgpg_error_version=1.62 \
    libgcrypt_version=1.12.4 \
    libbdplus_version=0.2.0 \
    libaacs_version=0.11.1 \
    libbluray_version=1.5.2 \
    libcddb_version=1.3.2 \
    libcdio_version=2.4.0 \
    libcdio_paranoia_version=2.0.2 \
    dav1d_version=1.5.5 \
    davs2_version=1.7 \
    rav1e_version=0.8.1 \
    libsrt_version=1.5.7 \
    twolame_version=0.4.0 \
    mp3lame_version=4.0 \
    fdk_aac_version=3.0.0 \
    opus_version=1.6.1 \
    libaom_version=3.15.3 \
    libtheora_version=1.2.0 \
    libvpx_version=1.17.0 \
    x264_version=stable \
    x265_version=4.2 \
    xavs2_version=1.4 \
    xvid_version=1.3.7 \
    libwebp_version=1.6.0 \
    openjpeg_version=2.5.4 \
    jpegsrc_version=10 \
    zimg_version=3.0.6 \
    frei0r_version=3.7.1 \
    libvpl_version=2.17.0 \
    libsvtav1_version=4.3.0 \
    amf_version=1.5.2 \
    nvcodec_version=13.0.19.1 \
    leptonica_version=1.87.0 \
    libtesseract_version=5.5.5 \
    sdl2_version=2.32.10 \
    shaderc_version=2026.5 \
    spirv_cross_checkout=f11ba9f0b21ba8fc15153d50a2a1ae31ab1cf8f7 \
    libplacebo_version=7.387.0

# Dependencies for building ffmpeg
RUN echo "------------------------------------------------------" \
    && echo "        _   _       __  __                      " \
    && echo "       | \ | | ___ |  \/  | ___ _ __ ___ _   _  " \
    && echo "       |  \| |/ _ \| |\/| |/ _ \ '__/ __| | | | " \
    && echo "       | |\  | (_) | |  | |  __/ | | (__| |_| | " \
    && echo "       |_| \_|\___/|_|  |_|\___|_|  \___|\__, | " \
    && echo "         _____ _____ __  __ ____  _____ _|___/  " \
    && echo "        |  ___|  ___|  \/  |  _ \| ____/ ___|   " \
    && echo "        | |_  | |_  | |\/| | |_) |  _|| |  _    " \
    && echo "        |  _| |  _| | |  | |  __/| |__| |_| |   " \
    && echo "        |_|   |_|   |_|  |_|_|   |_____\____|   " \
    && echo "" \
    && echo "------------------------------------------------------" \
    && echo "📦 Start base build" \
    && echo "------------------------------------------------------" \
    && echo "🔧 Start downloading and installing dependencies" \
    && echo "------------------------------------------------------"\
    && echo "🔄 Swapping apt mirror to Leaseweb NL for speed" \
    && sed -i 's|http://archive.ubuntu.com|http://nl.archive.ubuntu.com|g' /etc/apt/sources.list /etc/apt/sources.list.d/*.sources 2>/dev/null || true \
    && echo "🔄 Checking for updates" \
    && apt-get update >/dev/null 2>&1 \
    && echo "✅ Updating completed successfully" \
    && echo "------------------------------------------------------" \
    && echo "🔧 Installing dependencies" \
    && apt-get install -y --no-install-recommends \
    apt-utils \
    autoconf \
    automake \
    autopoint \
    autotools-dev \
    bison \
    build-essential \
    ca-certificates \
    cmake \
    curl \
    doxygen \
    fig2dev \
    flex \
    gettext \
    git \
    glslang-tools \
    glslc \
    gperf \
    groff \
    libc6 \
    libc6-dev \
    libssl-dev \
    libtool \
    libxext-dev \
    nasm \
    ninja-build \
    pkg-config \
    python3 \
    python3-pip \
    python3-dev \
    python3-venv \
    spirv-headers \
    subversion \
    texinfo \
    wget \
    xtrans-dev \
    xutils-dev \
    yasm >/dev/null 2>&1 \
    && apt-get autoremove -y >/dev/null 2>&1 && apt-get autoclean -y >/dev/null 2>&1 && apt-get clean -y >/dev/null 2>&1 \
    && rm -rf /var/lib/apt/lists/* /tmp/* /var/tmp/* \
    && echo "✅ Installations completed successfully" \
    && echo "------------------------------------------------------"

WORKDIR /build

# Configure git
RUN \
    echo "------------------------------------------------------" \
    && echo "🔄 Configuring Git" \
    && git config --global user.email "builder@nomercy.tv" \
    && git config --global user.name "Builder" \
    && git config --global advice.detachedHead false \
    # retry <command>: five attempts, pausing 30, 60, 90 then 120 seconds.
    # Output is captured rather than discarded, so a good build stays quiet
    # and a failing one prints what the server actually said. It was written
    # when this image made about sixty git clones from GitHub and GitHub
    # throttled the burst; the sources now come as files from the sources
    # mirror (fetch-source and fetch-pinned below), and the few plain
    # downloads that are left still run through this.
    && printf '%s\n' \
        '#!/bin/sh' \
        'n=1' \
        'out=$(mktemp)' \
        'until "$@" >"$out" 2>&1; do' \
        '  if [ "$n" -ge 5 ]; then' \
        '    echo "retry: giving up after $n attempts: $*" >&2' \
        '    tail -n 20 "$out" >&2' \
        '    rm -f "$out"' \
        '    exit 1' \
        '  fi' \
        '  echo "retry: attempt $n failed, waiting $((n * 30))s: $*" >&2' \
        '  sleep $((n * 30))' \
        '  n=$((n + 1))' \
        'done' \
        'rm -f "$out"' \
        > /usr/local/bin/retry \
    && chmod +x /usr/local/bin/retry \
    && echo "✅ Git configuration completed successfully"

# fetch-pinned <file> <sha256> <url>...: the first URL that serves a file with
# exactly that SHA-256 wins, each tried up to three times. The org's sources
# mirror comes first, the upstream origin after it, so a tarball that is not
# mirrored yet (or a mirror that is down) still builds, and a file that does
# not match its digest never does: it is deleted and the next source is tried.
RUN printf '%s\n' \
        '#!/bin/sh' \
        'out="$1"; want="$2"; shift 2' \
        'for url in "$@"; do' \
        '  for n in 1 2 3; do' \
        '    rm -f "$out"' \
        '    if wget -q -T 120 -O "$out" "$url"; then' \
        '      got=$(sha256sum "$out" | cut -d" " -f1)' \
        '      if [ "$got" = "$want" ]; then echo "fetch-pinned: $out from $url"; exit 0; fi' \
        '      echo "fetch-pinned: $url gave sha256 $got, expected $want" >&2' \
        '      break' \
        '    fi' \
        '    echo "fetch-pinned: attempt $n of $url failed" >&2' \
        '    sleep $((n * 15))' \
        '  done' \
        'done' \
        'rm -f "$out"' \
        'echo "fetch-pinned: no source served $out with sha256 $want" >&2' \
        'exit 1' \
        > /usr/local/bin/fetch-pinned \
    && chmod +x /usr/local/bin/fetch-pinned

# fetch-source <release> <sha256> <directory>: one source of the build, from
# the organisation's own copy (github.com/NoMercy-CI-Mirrors/sources, one
# release per source). The release holds <release>.tar.gz: the directory that
# `git clone` of that version gave, .git included, with the submodules the
# build needs. It is unpacked into <directory> only if it is the exact file
# pinned by the SHA-256.
#
# Every source used to be a clone from GitHub, about sixty for this image and
# more in each platform build. GitHub refuses a burst of that size from one
# address ("could not read Username for 'https://github.com'"), and on
# 2026-12-04 it refused the runner for longer than five retries last. A
# release file is one download and is not a git request.
#
# A version bump needs its file in the mirror first: tools/mirror-sources.
RUN printf '%s\n' \
        '#!/bin/sh' \
        'rel="$1"; want="$2"; dir="$3"' \
        'tmp="/tmp/${rel}.tar.gz"' \
        'retry fetch-pinned "$tmp" "$want" "https://github.com/NoMercy-CI-Mirrors/sources/releases/download/${rel}/${rel}.tar.gz" || exit 1' \
        'mkdir -p "$dir" && tar -xzf "$tmp" -C "$dir" --strip-components=1 --no-same-owner && rm -f "$tmp" && exit 0' \
        'echo "fetch-source: cannot unpack ${rel} into ${dir}" >&2' \
        'rm -f "$tmp"' \
        'exit 1' \
        > /usr/local/bin/fetch-source \
    && chmod +x /usr/local/bin/fetch-source

# Install meson >= 1.4.0 via pip (required for glib 2.86+)
RUN \
    echo "------------------------------------------------------" \
    && echo "🔄 Installing Meson via pip" \
    # Quoted: unquoted, the shell reads `>=1.4.0` as a redirect, writes a file
    # called `=1.4.0` into /build and installs whatever meson pip offers.
    && python3 -m pip install --no-cache-dir --break-system-packages 'meson>=1.4.0' >/dev/null 2>&1 \
    && echo "✅ Meson installation completed successfully ($(meson --version))" \
    && echo "------------------------------------------------------"

# Install rust and cargo-c
ENV CARGO_HOME="/opt/cargo" RUSTUP_HOME="/opt/rustup" PATH="/opt/cargo/bin:${PATH}"
RUN \
    echo "------------------------------------------------------" \
    && echo "🔄 Start downloading and installing Rust and Cargo" \
    && curl https://sh.rustup.rs -sSf | bash -s -- -y --no-modify-path >/dev/null 2>&1 \
    && cargo install cargo-c >/dev/null 2>&1 && rm -rf "${CARGO_HOME}"/registry "${CARGO_HOME}"/git \
    && echo "✅ Installations completed successfully" \
    && echo "------------------------------------------------------"

# Download iconv
RUN \
    echo "------------------------------------------------------" \
    && echo "🔄 Start downloading iconv" \
    && fetch-pinned libiconv.tar.gz 9a06844846d664d7122161700c10a64480d7c7bcead3091925a785b38c91edab \
        https://github.com/NoMercy-CI-Mirrors/sources/releases/download/libiconv-${iconv_version}/libiconv-${iconv_version}.tar.gz \
        https://ftpmirror.gnu.org/libiconv/libiconv-${iconv_version}.tar.gz \
        https://ftp.gnu.org/gnu/libiconv/libiconv-${iconv_version}.tar.gz \
    && tar -xvf libiconv.tar.gz >/dev/null 2>&1 && rm libiconv.tar.gz && mv libiconv-* iconv \
    # && git clone --branch v${iconv_version} https://github.com/NoMercy-CI-Mirrors/libiconv.git iconv >/dev/null 2>&1 \
    && echo "✅ Download completed successfully" \
    && echo "------------------------------------------------------"

# Download libxml2
RUN \
    echo "------------------------------------------------------" \
    && echo "🔄 Start downloading libxml2" \
    && fetch-source libxml2-${libxml2_version}-96498992efa4 a253a8c0888cbdbf9151c77a5d0526f48294e378f5bc35070927f89e5948bf5d libxml2 \
    && echo "✅ Download completed successfully" \
    && echo "------------------------------------------------------"

# Download zlib
RUN \
    echo "------------------------------------------------------" \
    && echo "🔄 Start downloading zlib" \
    && fetch-source zlib-${zlib_version} 42fcc52bc130e5a41ac48783bbf03b286dc3a8d21babb7eae5d80572f5e851f8 zlib \
    && echo "✅ Download completed successfully" \
    && echo "------------------------------------------------------"

# Download fftw3 
RUN \
    echo "------------------------------------------------------" \
    && echo "🔄 Start downloading fftw3" \
    && retry wget -O fftw3.tar.gz https://github.com/NoMercy-CI-Mirrors/sources/releases/download/fftw-${fftw3_version}/fftw-${fftw3_version}.tar.gz \
    && tar -xvf fftw3.tar.gz >/dev/null 2>&1 && rm fftw3.tar.gz && mv fftw-${fftw3_version} fftw3 \
    # && git clone --branch fftw-${fftw3_version} https://github.com/FFTW/fftw3.git fftw3 >/dev/null 2>&1 \
    && echo "✅ Download completed successfully" \
    && echo "------------------------------------------------------"

# Download freetype
# replace - with . for ${freetype_version}

RUN \
    echo "------------------------------------------------------" \
    && echo "🔄 Start downloading freetype" \
    # savannah 302-redirects to a rotating mirror pool and some mirrors return
    # 5xx, which wget reports as exit 8. Retry so one bad mirror does not kill
    # the whole base build; each attempt re-follows the redirect afresh. When
    # the pool is down altogether (2026-09-06: every attempt failed within a
    # second, twice) the same tarball comes from SourceForge instead.
    # 2.15.0: signed by Werner Lemberg (E30674707856409FF1948010BE6C3AAC63AD8E3F), checked 2026-11-12.
    && fetch-pinned freetype.tar.gz 9186627467a616d9a9e3e574748ac0c45fa77398e6364edef3041a8ba8d92f64 \
        https://github.com/NoMercy-CI-Mirrors/sources/releases/download/freetype-$(echo ${freetype_version} | tr '-' '.')/freetype-$(echo ${freetype_version} | tr '-' '.').tar.gz \
        https://download.savannah.gnu.org/releases/freetype/freetype-$(echo ${freetype_version} | tr '-' '.').tar.gz \
        https://download.sourceforge.net/freetype/freetype-$(echo ${freetype_version} | tr '-' '.').tar.gz \
    && tar -xzf freetype.tar.gz >/dev/null 2>&1 && rm freetype.tar.gz && mv freetype-$(echo ${freetype_version} | tr '-' '.') freetype \
    # && git clone --branch VER-${freetype_version} https://github.com/NoMercy-CI-Mirrors/freetype.git freetype >/dev/null 2>&1 \
    && echo "✅ Download completed successfully" \
    && echo "------------------------------------------------------"

# Download fribidi
RUN \
    echo "------------------------------------------------------" \
    && echo "🔄 Start downloading fribidi" \
    && fetch-pinned fribidi-${fribidi_version}.tar.xz 1de5e8073d035388b71d0b2d452b1da1f8caeea8a7702997b401fe1b6250727f \
        https://github.com/NoMercy-CI-Mirrors/sources/releases/download/fribidi-${fribidi_version}/fribidi-${fribidi_version}.tar.xz \
        https://github.com/fribidi/fribidi/releases/download/v${fribidi_version}/fribidi-${fribidi_version}.tar.xz \
    && tar -xJf fribidi-${fribidi_version}.tar.xz >/dev/null 2>&1 && rm fribidi-${fribidi_version}.tar.xz && mv fribidi-${fribidi_version} fribidi \
    # && git clone --branch v${fribidi_version} https://github.com/fribidi/fribidi.git fribidi >/dev/null 2>&1 \
    && echo "✅ Download completed successfully" \
    && echo "------------------------------------------------------"

# Download libogg
RUN \
    echo "------------------------------------------------------" \
    && echo "🔄 Start downloading libogg" \
    && fetch-source libogg-${libogg_version} 8ee7f9dff7bae440a44422c1b65e4416a871089e375a282b8f42d0ccb078e9b1 libogg \
    && echo "✅ Download completed successfully" \
    && echo "------------------------------------------------------"

# Download openssl
#
# 4.0.4 (2026-12-01) carries the fixes of OpenSSL's advisories of 2026-11-10,
# -17, -24 and 2026-12-01: CVE-2026-88822, -88823, -95691, -95692, -107496
# (11-10), -35190, -107493, -124709 (11-17), -107494, -121482, -84784, -84785,
# -84786 (11-24), -120665, -120667, -123780 (12-01), and the AES-SIV fix
# a35cd3a5 (CVE-2026-120666). scripts/08-openssl.sh applies the four security
# fixes the 4.0 branch has gained after the tag.
#
# This is OpenSSL's own release tarball, pinned by the SHA-256 OpenSSL
# publishes next to it. It is the tree of the tag: each of its 6052 files is
# byte for byte the file at tag openssl-4.0.4 (commit 17b1bb35), and the 61
# files only the tag has are repository housekeeping (.github, dev/release*,
# .gitmodules and the like).
#
# Until v1.0.50 the build cloned the tag and then fetched its submodules:
# sixteen more clones from GitHub, test suites and fuzz corpora. Nothing in
# the build uses them and the tarball has none of them. That fetch is what
# failed the first two CI builds of this image with OpenSSL 4.0.4.
RUN \
    echo "------------------------------------------------------" \
    && echo "🔄 Start downloading openssl" \
    && fetch-pinned openssl.tar.gz ${openssl_sha256} \
        https://github.com/NoMercy-CI-Mirrors/sources/releases/download/openssl-${openssl_version}/openssl-${openssl_version}.tar.gz \
        https://github.com/openssl/openssl/releases/download/openssl-${openssl_version}/openssl-${openssl_version}.tar.gz \
    && tar -xzf openssl.tar.gz && rm openssl.tar.gz && mv openssl-${openssl_version} openssl \
    && echo "✅ Download completed successfully" \
    && echo "------------------------------------------------------"

# Download fontconfig
RUN \
    echo "------------------------------------------------------" \
    && echo "🔄 Start downloading fontconfig" \
    && fetch-source fontconfig-${fontconfig_version} 659200e6fc725d70a32889f0a7330bdfc8967c100e16c8446af1be10c201231e fontconfig \
    && echo "✅ Download completed successfully" \
    && echo "------------------------------------------------------"

# Download libpciaccess
RUN \
    echo "------------------------------------------------------" \
    && echo "🔄 Start downloading libpciaccess" \
    && fetch-source libpciaccess-${libpciaccess_version} 8490a29610d32abcbc74cde5049aec0201e73e5cf4b02837a8c667542db979d5 libpciaccess \
    && echo "✅ Download completed successfully" \
    && echo "------------------------------------------------------"

# Download xcbproto
RUN \
    echo "------------------------------------------------------" \
    && echo "🔄 Start downloading xcbproto" \
    && fetch-source xcbproto-${xcbproto_version} d15686a1f2135352dcdbee5e64f236ec6cd06767195971df0b444ce414770800 xcbproto \
    && echo "✅ Download completed successfully" \
    && echo "------------------------------------------------------"

# Download xproto
RUN \
    echo "------------------------------------------------------" \
    && echo "🔄 Start downloading xproto" \
    && fetch-source xproto-${xorgproto_version} 0dde6f77e1e772c97023bf7189eb9a91242b8a4910627187f474958dbfc496ce xproto \
    && echo "✅ Download completed successfully" \
    && echo "------------------------------------------------------"

# Download xtrans
RUN \
    echo "------------------------------------------------------" \
    && echo "🔄 Start downloading xtrans" \
    && fetch-source libxtrans-${xtranx_version} 222ce8bb3a1430962a4e9255f23ff777e5c75cb7f859902af338e4ab3ad908a9 libxtrans \
    && echo "✅ Download completed successfully" \
    && echo "------------------------------------------------------"

# Download libxcb
RUN \
    echo "------------------------------------------------------" \
    && echo "🔄 Start downloading libxcb" \
    && fetch-source libxcb-${libxcb_version} a7db0a2266a11f68dae16149905c8af618fc7ad7e582ab5a598237d93a2cf52c libxcb \
    && echo "✅ Download completed successfully" \
    && echo "------------------------------------------------------"

# Download libx11
RUN \
    echo "------------------------------------------------------" \
    && echo "🔄 Start downloading libx11" \
    && fetch-source libx11-${libx11_version} 2faa5824602d27c6187bd0f00fad0821d82ba0cb9551af5a73cd7e98a1b11b3d libx11 \
    && echo "✅ Download completed successfully" \
    && echo "------------------------------------------------------"

# Download libxfixes
RUN \
    echo "------------------------------------------------------" \
    && echo "🔄 Start downloading libxfixes" \
    && fetch-source libxfixes-${libXfixed_version} d7e2ecbe4a6b3574d5060079824d13ca96eb76bc0d095a28f42a8511d1f300cd /build/libxfixes \
    && echo "✅ Download completed successfully" \
    && echo "------------------------------------------------------"

# Download libdrm
RUN \
    echo "------------------------------------------------------" \
    && echo "🔄 Start downloading libdrm" \
    && fetch-source libdrm-${libdrm_version} 191c8a964a7c695c775abf074f9dfee3631f89345073265de6b1bbcc9e554944 libdrm \
    && echo "✅ Download completed successfully" \
    && echo "------------------------------------------------------"

# Download harfbuzz
RUN \
    echo "------------------------------------------------------" \
    && echo "🔄 Start downloading harfbuzz" \
    && fetch-source harfbuzz-${harfbuzz_version} 838748cd1304ed506440d087c13849d2ad941fcfdf79453e14f1e80d8adfe5a6 harfbuzz \
    && echo "✅ Download completed successfully" \
    && echo "------------------------------------------------------"

# Download vulkan-headers
RUN \
    echo "------------------------------------------------------" \
    && echo "🔄 Start downloading vulkan-headers" \
    && fetch-source vulkan-headers-${vulkan_headers_version} 9bda11840c629608387b9fd544b199557411a11282467013bd2bdc3d1b966ef1 vulkan-headers \
    && echo "✅ Download completed successfully" \
    && echo "------------------------------------------------------"

# Download libudfread
RUN \
    echo "------------------------------------------------------" \
    && echo "🔄 Start downloading libudfread" \
    && fetch-source libudfread-${libudfread_version} cbc652926ce24a86b4ecebf94cc518271cf43fe9b42d8d36c3c91fd452f43e7c libudfread \
    && echo "✅ Download completed successfully" \
    && echo "------------------------------------------------------"

# Download libvorbis
RUN \
    echo "------------------------------------------------------" \
    && echo "🔄 Start downloading libvorbis" \
    && fetch-source libvorbis-${libvorbis_version} ecb146ff5cac2fbbc78ee0d1af4e037598cee78cbae977595ec057e4c0399751 libvorbis \
    && echo "✅ Download completed successfully" \
    && echo "------------------------------------------------------"

# Download libvmaf
RUN \
    echo "------------------------------------------------------" \
    && echo "🔄 Start downloading libvmaf" \
    && fetch-source libvmaf-${libvmaf_version} e2a3405eefeb3eb21fcede67233463b65fb16349b4c6139b2750a63d8b957c9d libvmaf \
    && echo "✅ Download completed successfully" \
    && echo "------------------------------------------------------"

# Download avisynth
RUN \
    echo "------------------------------------------------------" \
    && echo "🔄 Start downloading avisynth" \
    && fetch-source avisynth-${avisynth_version} a41ef14ed43deb311f93b7fd86c5acc91a1c1039cec94ebfca6309087dc11264 avisynth \
    && echo "✅ Download completed successfully" \
    && echo "------------------------------------------------------"

# Download chromaprint
RUN \
    echo "------------------------------------------------------" \
    && echo "🔄 Start downloading chromaprint" \
    && fetch-source chromaprint-${chromaprint_version} 53dd0e6bf8e87b58248925ea1404a7622a65abf5024d8abca70d8f7487f0ebdd chromaprint \
    && echo "✅ Download completed successfully" \
    && echo "------------------------------------------------------"

# Download shaderc
RUN \
    echo "------------------------------------------------------" \
    && echo "🔄 Start downloading shaderc" \
    && fetch-source shaderc-${shaderc_version}-19dcc644e314 c1bc4871296c3705c9d90b154d7bcea012d3c2d61561cfa6bccf7c9797c3a880 shaderc \
    && echo "✅ Download completed successfully" \
    && echo "------------------------------------------------------"

# Download libass
RUN \
    echo "------------------------------------------------------" \
    && echo "🔄 Start downloading libass" \
    && fetch-source libass-${libass_version} 259ee327ca28e6bd8bd6bf483a8388aedd597e5419b8c824eeb710a3ac1bb414 libass \
    && echo "✅ Download completed successfully" \
    && echo "------------------------------------------------------"

# Download libva
RUN \
    echo "------------------------------------------------------" \
    && echo "🔄 Start downloading libva" \
    && fetch-source libva-${libva_version} e0b7a20f9f5db4f78eeedc2c79a67166e0a5c2795b213d5a2d8d50b461ab1f24 libva \
    && echo "✅ Download completed successfully" \
    && echo "------------------------------------------------------"

# Download libgpg-error
RUN \
    echo "------------------------------------------------------" \
    && echo "🔄 Start downloading libgpg-error" \
    && fetch-source libgpg-error-${libgpg_error_version} 6a7dac1f80990732ef2150eadfd72b55f63420ac4307493b79b8f39641912726 libgpg-error \
    && echo "✅ Download completed successfully" \
    && echo "------------------------------------------------------"

# Download libgcrypt
RUN \
    echo "------------------------------------------------------" \
    && echo "🔄 Start downloading libgcrypt" \
    && fetch-source libgcrypt-${libgcrypt_version} 1723e3929c042d7ab2f99c24a3a6f5efee0cc52532fe8f6fe1b92ebf17d65b6e libgcrypt \
    && echo "✅ Download completed successfully" \
    && echo "------------------------------------------------------"

# Download libbdplus
RUN \
    echo "------------------------------------------------------" \
    && echo "🔄 Start downloading libbdplus" \
    && fetch-source libbdplus-${libbdplus_version} b6df2bfc82357c5918f7e1d87d12a26e6e70faa23fd82e19e355969e7060e22d libbdplus \
    && echo "✅ Download completed successfully" \
    && echo "------------------------------------------------------"

# Download libaacs
RUN \
    echo "------------------------------------------------------" \
    && echo "🔄 Start downloading libaacs" \
    && fetch-source libaacs-${libaacs_version} 79ddb23ef038716a7d55cc6e4c27058acbc03c31b0bb9c7f0f144dc310ea82ad libaacs \
    && echo "✅ Download completed successfully" \
    && echo "------------------------------------------------------"

# Download libbluray
RUN \
    echo "------------------------------------------------------" \
    && echo "🔄 Start downloading libbluray" \
    && fetch-source libbluray-${libbluray_version} d2169996f96f910c3009f8097eb0955e30b74a9f779a38da614ce26760c870bd libbluray \
    && echo "✅ Download completed successfully" \
    && echo "------------------------------------------------------"

# Download libcddb
RUN \
    echo "------------------------------------------------------" \
    && echo "🔄 Start downloading libcddb" \
    && retry wget -O libcddb.tar.gz https://github.com/NoMercy-CI-Mirrors/sources/releases/download/libcddb-${libcddb_version}/libcddb-${libcddb_version}.tar.gz \
    && tar -xvf libcddb.tar.gz >/dev/null 2>&1 && rm libcddb.tar.gz \
    && mv libcddb-* libcddb \
    && echo "✅ Download completed successfully" \
    && echo "------------------------------------------------------"

# Download libcdio
RUN \
    echo "------------------------------------------------------" \
    && echo "🔄 Start downloading libcdio" \
    && fetch-source libcdio-${libcdio_version} fc55d74d924cec3d676eeabbb93e7f5a8b22046aef76e106cc6f16536bb57f01 libcdio \
    && echo "✅ Download completed successfully" \
    && echo "------------------------------------------------------"

# Download libcdio-paranoia
RUN \
    echo "------------------------------------------------------" \
    && echo "🔄 Start downloading libcdio-paranoia" \
    && fetch-source libcdio-paranoia-10.2-${libcdio_paranoia_version} a5f41e77d05da0564b35bb8df89bd62fb93f568d7acb45d1fb386068f10178ae libcdio-paranoia \
    && echo "✅ Download completed successfully" \
    && echo "------------------------------------------------------"

# Download dav1d
RUN \
    echo "------------------------------------------------------" \
    && echo "🔄 Start downloading dav1d" \
    && fetch-source libdav1d-${dav1d_version} 7a8735ae171312e33962d5413f2f4a925467146838bf762f5b639942e69ab21a libdav1d \
    && echo "✅ Download completed successfully" \
    && echo "------------------------------------------------------"

# Download dav2
RUN \
    echo "------------------------------------------------------" \
    && echo "🔄 Start downloading davs2" \
    && fetch-source libdavs2-${davs2_version} 160542a9f84e18a0321e0cd6829d0955225ab1e7034fc3e0fd27dadf3e604dff libdavs2 \
    && echo "✅ Download completed successfully" \
    && echo "------------------------------------------------------"

# Download rav1e
RUN \
    echo "------------------------------------------------------" \
    && echo "🔄 Start downloading rav1e" \
    && fetch-source librav1e-${rav1e_version} e08663514f3ac79b35b9aafeede380ae963f37c442ee389e2b5f2168177ec697 librav1e \
    && echo "✅ Download completed successfully" \
    && echo "------------------------------------------------------"

# Download libsrt
RUN \
    echo "------------------------------------------------------" \
    && echo "🔄 Start downloading libsrt" \
    && fetch-source libsrt-${libsrt_version} bb3c6308ffccbe651a26cec714c86ecef0a17e587dc4af83b8f69d0bca2d901e libsrt \
    && echo "✅ Download completed successfully" \
    && echo "------------------------------------------------------"

# Download twolame
RUN \
    echo "------------------------------------------------------" \
    && echo "🔄 Start downloading twolame" \
    && fetch-source twolame-${twolame_version} 036a87e3ba14e06790eee1036be427bc294839c53dfe3090ca474e54390b4d10 twolame \
    && echo "✅ Download completed successfully" \
    && echo "------------------------------------------------------"

# Download mp3lame
RUN \
    echo "------------------------------------------------------" \
    && echo "🔄 Start downloading mp3lame" \
    && fetch-pinned mp3lame.tar.gz 3df5124d5ad3a98312ffd7ba6a9b36230e4f8a3e66d3ce0f425e336c32d216eb \
        https://github.com/NoMercy-CI-Mirrors/sources/releases/download/lame-${mp3lame_version}/lame-${mp3lame_version}.tar.gz \
        https://downloads.sourceforge.net/project/lame/lame/${mp3lame_version}/lame-${mp3lame_version}.tar.gz \
    && tar -xzf mp3lame.tar.gz >/dev/null 2>&1 && rm mp3lame.tar.gz && mv lame-${mp3lame_version} lame \
    && echo "✅ Download completed successfully" \
    && echo "------------------------------------------------------"

# Download fdk-aac
RUN \
    echo "------------------------------------------------------" \
    && echo "🔄 Start downloading fdk-aac" \
    && fetch-pinned fdk-aac.tar.gz 8538ea8f0f9915e460c106a13e1866a9e13c7ee48c1b67d0b2cf7b4e8159bd1a \
        https://github.com/NoMercy-CI-Mirrors/sources/releases/download/fdk-aac-${fdk_aac_version}/fdk-aac-${fdk_aac_version}.tar.gz \
        https://github.com/mstorsjo/fdk-aac/archive/v${fdk_aac_version}.tar.gz \
    && tar -xzf fdk-aac.tar.gz >/dev/null 2>&1 && rm fdk-aac.tar.gz && mv fdk-aac-* fdk-aac \
    && echo "✅ Download completed successfully" \
    && echo "------------------------------------------------------"

# Download Opus
RUN \
    echo "------------------------------------------------------" \
    && echo "🔄 Start downloading opus" \
    && fetch-source opus-${opus_version} 707a7ed226726c77a5331feda89d5e39fe43c9955cec1147a9e7703cc35a35d7 opus \
    && echo "✅ Download completed successfully" \
    && echo "------------------------------------------------------"

# Download libaom
RUN \
    echo "------------------------------------------------------" \
    && echo "🔄 Start downloading libaom" \
    && fetch-source libaom-${libaom_version} c444f50600444bdb41a1c3f8dba570d3ca8a51d042397148370f8412391930f5 libaom \
    && echo "✅ Download completed successfully" \
    && echo "------------------------------------------------------"

# Download libtheora
RUN \
    echo "------------------------------------------------------" \
    && echo "🔄 Start downloading libtheora" \
    && fetch-source libtheora-${libtheora_version} 6253fb533d78f058b404e960207df3e0981ddbb1f06c94e8feb6d5b9fbd642f8 libtheora \
    && echo "✅ Download completed successfully" \
    && echo "------------------------------------------------------"

# Download libsvtav1
RUN \
    echo "------------------------------------------------------" \
    && echo "🔄 Start downloading libsvtav1" \
    && fetch-source libsvtav1-${libsvtav1_version} fd22f89d52528d361270b63ab415a05bcb2ebae7b990ec69911c0553aa73ed82 libsvtav1 \
    && echo "✅ Download completed successfully" \
    && echo "------------------------------------------------------"

# Download libvpx
RUN \
    echo "------------------------------------------------------" \
    && echo "🔄 Start downloading libvpx" \
    && fetch-source libvpx-${libvpx_version} cbd66fdc459b056fee22526b8689d96d8823bd0b63c198e45430ea3b95e64a8e libvpx \
    && echo "✅ Download completed successfully" \
    && echo "------------------------------------------------------"

# Download x264
RUN \
    echo "------------------------------------------------------" \
    && echo "🔄 Start downloading x264" \
    && fetch-source x264-${x264_version}-b35605ace3dd c0302bebe128cc7c8db5b81918372e8192f7c6828e6a59689f5a8239885e5591 x264 \
    && echo "✅ Download completed successfully" \
    && echo "------------------------------------------------------"

# Download x265
RUN \
    echo "------------------------------------------------------" \
    && echo "🔄 Start downloading x265" \
    && fetch-source x265-${x265_version} ad0786df9f8bb04db0a619a4dca63974ad5c3354d51ce218e2b228b17537b977 x265 \
    && echo "✅ Download completed successfully" \
    && echo "------------------------------------------------------"

# Download xavs2
RUN \
    echo "------------------------------------------------------" \
    && echo "🔄 Start downloading xavs2" \
    && fetch-source libxavs2-${xavs2_version} 4004c7808a0f999b70ff9aa412f6a3bb709187ae50ed1d30e42e1e226da53281 libxavs2 \
    && echo "✅ Download completed successfully" \
    && echo "------------------------------------------------------"

# Download xvidcore
RUN \
    echo "------------------------------------------------------" \
    && echo "🔄 Start downloading xvidcore" \
    && retry wget -O xvidcore.tar.gz https://github.com/NoMercy-CI-Mirrors/sources/releases/download/xvidcore-${xvid_version}/xvidcore-${xvid_version}.tar.gz \
    && tar -xzf xvidcore.tar.gz >/dev/null 2>&1 && rm xvidcore.tar.gz \
    && echo "✅ Download completed successfully" \
    && echo "------------------------------------------------------"

# Download libwebp
RUN \
    echo "------------------------------------------------------" \
    && echo "🔄 Start downloading libwebp" \
    && retry wget -O libwebp.tar.gz https://github.com/NoMercy-CI-Mirrors/sources/releases/download/libwebp-${libwebp_version}/libwebp-${libwebp_version}.tar.gz \
    && tar -xzf libwebp.tar.gz >/dev/null 2>&1 && rm libwebp.tar.gz && mv libwebp-${libwebp_version} libwebp \
    && echo "✅ Download completed successfully" \
    && echo "------------------------------------------------------"

# Download openjpeg
RUN \
    echo "------------------------------------------------------" \
    && echo "🔄 Start downloading openjpeg" \
    && fetch-source openjpeg-${openjpeg_version} 30d31b3b720c95887b02a87591a39e96af59ee34619862ea23ea75467f30a218 openjpeg \
    && echo "✅ Download completed successfully" \
    && echo "------------------------------------------------------" \
    && echo "------------------------------------------------------" \
    && echo "🔄 Start downloading jpeg" \
    && retry wget -O jpegsrc.v${jpegsrc_version}.tar.gz https://github.com/NoMercy-CI-Mirrors/sources/releases/download/jpegsrc-v${jpegsrc_version}/jpegsrc.v${jpegsrc_version}.tar.gz \
    && tar -xzf jpegsrc.v${jpegsrc_version}.tar.gz >/dev/null 2>&1 && mv jpeg-${jpegsrc_version} jpeg && rm jpegsrc.v${jpegsrc_version}.tar.gz \
    && echo "✅ Download completed successfully" \
    && echo "------------------------------------------------------"

# Download zimg
RUN \
    echo "------------------------------------------------------" \
    && echo "🔄 Start downloading zimg" \
    && fetch-source zimg-${zimg_version} 52e5768af0f8d8e78e5f4f2a59e16f9459df3da7fb19e45e84e2eb4ae60fc8a6 zimg \
    && echo "✅ Download completed successfully" \
    && echo "------------------------------------------------------"

# Download frei0r
RUN \
    echo "------------------------------------------------------" \
    && echo "🔄 Start downloading frei0r" \
    && fetch-source frei0r-${frei0r_version} e024b4f7bab2bb168f60fe466e18086b8e18b2b609ef46e3433bdba490f9bd85 frei0r \
    && echo "✅ Download completed successfully" \
    && echo "------------------------------------------------------"

# Download libvpl
RUN \
    echo "------------------------------------------------------" \
    && echo "🔄 Start downloading libvpl" \
    && fetch-source libvpl-${libvpl_version} f6ebaca085ff29a389407858e4160a31720e007fb3956c96344672f99f346487 libvpl \
    && echo "✅ Download completed successfully" \
    && echo "------------------------------------------------------"

# Download amf
RUN \
    echo "------------------------------------------------------" \
    && echo "🔄 Start downloading amf" \
    && fetch-source amf-${amf_version} d9bee7958216cfed7b108d89dcb12181df2d3cf03c2ce3a77d161bf897284de0 amf \
    && echo "✅ Download completed successfully" \
    && echo "------------------------------------------------------"

# Download ffnvcodec
RUN \
    echo "------------------------------------------------------" \
    && echo "🔄 Start downloading ffnvcodec" \
    && fetch-source ffnvcodec-${nvcodec_version} 45355cd475c55a8cb23d858fdddccf03fee616d9e260f1296924f8994537cb1c ffnvcodec \
    && echo "✅ Download completed successfully" \
    && echo "------------------------------------------------------"

# Download giflib
RUN \
    echo "------------------------------------------------------" \
    && echo "🔄 Start downloading giflib" \
    # 6.1.3: MD5 equal to the one SourceForge publishes, checked 2026-11-12.
    && fetch-pinned giflib-6.1.3.tar.gz b65b66b99f0424b93525f987386f22fc5efb9da2bfc92ad4a532249aaffbab0e \
        https://github.com/NoMercy-CI-Mirrors/sources/releases/download/giflib-6.1.3/giflib-6.1.3.tar.gz \
        https://download.sourceforge.net/giflib/giflib-6.1.3.tar.gz \
    && tar -xvzf giflib-6.1.3.tar.gz >/dev/null 2>&1 && mv giflib-6.1.3 giflib && rm giflib-6.1.3.tar.gz \
    && echo "✅ Download completed successfully" \
    && echo "------------------------------------------------------"

# Download libpng
RUN \
    echo "------------------------------------------------------" \
    && echo "🔄 Start downloading libpng" \
    # 1.6.59: MD5 equal to the one SourceForge publishes, checked 2026-11-12.
    && fetch-pinned libpng-1.6.59.tar.gz 86a3e4b501f7f50e392c4e456ea158893e9a595b1c63eb88c7bb9f6cf8772dad \
        https://github.com/NoMercy-CI-Mirrors/sources/releases/download/libpng-1.6.59/libpng-1.6.59.tar.gz \
        https://download.sourceforge.net/libpng/libpng-1.6.59.tar.gz \
    && tar -xvf libpng-1.6.59.tar.gz >/dev/null 2>&1 && mv libpng-1.6.59 libpng && rm -f libpng-1.6.59.tar.gz \
    && echo "✅ Download completed successfully" \
    && echo "------------------------------------------------------"

# Download libjpeg-turbo
RUN \
    echo "------------------------------------------------------" \
    && echo "🔄 Start downloading libjpeg-turbo" \
    && fetch-source libjpeg-turbo-3.2.1 cb507bf7a519a1503bb0e3b6d7258409c05b7b2513eb4a4f15e41a502c064f72 /build/libjpeg-turbo \
    && echo "✅ Download completed successfully" \
    && echo "------------------------------------------------------"

# Download libtiff
RUN \
    echo "------------------------------------------------------" \
    && echo "🔄 Start downloading libtiff" \
    && fetch-source libtiff-4.7.2 17fa5f4ac0141a1c988623f92329e0cede65899206a82ba6cd64a44ddb2b78eb /build/libtiff \
    && echo "✅ Download completed successfully" \
    && echo "------------------------------------------------------"

# Download leptonica
RUN \
    echo "------------------------------------------------------" \
    && echo "🔄 Start downloading leptonica" \
    && fetch-source leptonica-${leptonica_version} 335db0cb5b1571696ea9c2d91f6a7b2c8f32b3c23bf413ebd6eb39b2972cd198 leptonica \
    && echo "✅ Download completed successfully" \
    && echo "------------------------------------------------------"

# Download libtesseract (for OCR)
RUN \
    echo "------------------------------------------------------" \
    && echo "🔄 Start downloading libtesseract" \
    && fetch-source libtesseract-${libtesseract_version} c44fb0f88c0a4e0e6f70b6b415bb47f0442ccc8b9c99248038267f18602a49ff libtesseract \
    && echo "✅ Download completed successfully" \
    && echo "------------------------------------------------------"

# Download SDL2
RUN \
    echo "------------------------------------------------------" \
    && echo "🔄 Start downloading SDL2" \
    && fetch-source sdl2-${sdl2_version} a027cd2738dbb70b4d0f090fcadf649ed222dcdb0ad4c7df69d8b1879b45fe04 sdl2 \
    && echo "✅ Download completed successfully" \
    && echo "------------------------------------------------------"

# Download spirv-cross
RUN \
    echo "------------------------------------------------------" \
    && echo "🔄 Start downloading spirv-cross" \
    && fetch-source spirv-cross-f11ba9f0b21b 255152fba7df8210b5740893acc0cf1f867c438da1cdcc8ae0ab08c5d174a240 spirv-cross \
    && test "$(git -C spirv-cross rev-parse HEAD)" = "${spirv_cross_checkout}" \
    && echo "✅ Download completed successfully" \
    && echo "------------------------------------------------------"

# Download libplacebo
RUN \
    echo "------------------------------------------------------" \
    && echo "🔄 Start downloading libplacebo" \
    # The tag, not the moving `release` branch. libplacebo_version above was
    # declared and never read, so every build took whatever `release` held that
    # day. On 2026-10-04 that branch and tag v7.360.1 point at the same commit
    # (cee9b076f2c6), so this changes nothing today and freezes it from here.
    # The source holds the submodules (git submodule update --init
    # --recursive, which 45-vulkan.sh used to run in every platform build).
    && fetch-source libplacebo-${libplacebo_version} 23bb96303d75905be6d67983e0bd1a0f54b70cf97a68afd8bf863f51a987ca95 libplacebo \
    && echo "✅ Download completed successfully" \
    && echo "------------------------------------------------------"

# Download ffmpeg
RUN \
    echo "------------------------------------------------------" \
    && echo "🔄 Start downloading FFmpeg" \
    # 9.1: the release tarball, signed by the FFmpeg release signing key
    # (FCF986EA15E6E293A5644F10B4322F04D67658D8), checked 2026-11-21.
    && fetch-pinned ffmpeg.tar.bz2 1ba978f21a9cdf3506a98afb6b410f62c42a7225b08952ff437204156dfe7bef \
        https://github.com/NoMercy-CI-Mirrors/sources/releases/download/ffmpeg-${ffmpeg_source_version}/ffmpeg-${ffmpeg_source_version}.tar.bz2 \
        https://ffmpeg.org/releases/ffmpeg-${ffmpeg_source_version}.tar.bz2 \
    && tar -xjf ffmpeg.tar.bz2 >/dev/null 2>&1 && rm ffmpeg.tar.bz2 && mv ffmpeg-${ffmpeg_source_version} ffmpeg \
    && echo "✅ Download completed successfully" \
    && echo "------------------------------------------------------"

RUN mkdir -p /output

WORKDIR /

RUN echo "------------------------------------------------------" \
    && echo "📦 Base build completed successfully" \
    && echo "------------------------------------------------------"


CMD ["rm", "-f", "/output/*.tar.gz"]
