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
    vulkan_headers_version=1.4.369 \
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
    shaderc_version=2026.4 \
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
    # Every download below runs through this. The image makes ~70 unauthenticated
    # fetches, about sixty of them git clones from GitHub, and GitHub throttles a
    # burst that size: the refusal lands late in the chain and looks like a
    # missing repository ("could not read Username for 'https://github.com'").
    # freetype, libsrt, leptonica and spirv-cross each failed a build that way.
    # Five attempts, pausing 30, 60, 90 then 120 seconds, because a throttle
    # outlasts a shorter wait. Output is captured rather than discarded, so a
    # good build stays quiet and a failing one prints what the server actually
    # said; the old `>/dev/null 2>&1` on every download is precisely why a
    # throttled clone was indistinguishable from a deleted tag.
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
    && retry git clone --branch ${libxml2_version} https://github.com/GNOME/libxml2.git libxml2 \
    && echo "✅ Download completed successfully" \
    && echo "------------------------------------------------------"

# Download zlib
RUN \
    echo "------------------------------------------------------" \
    && echo "🔄 Start downloading zlib" \
    && retry git clone --branch v${zlib_version} https://github.com/madler/zlib.git zlib \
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
    && retry wget https://github.com/fribidi/fribidi/releases/download/v${fribidi_version}/fribidi-${fribidi_version}.tar.xz \
    && tar -xJf fribidi-${fribidi_version}.tar.xz >/dev/null 2>&1 && rm fribidi-${fribidi_version}.tar.xz && mv fribidi-${fribidi_version} fribidi \
    # && git clone --branch v${fribidi_version} https://github.com/fribidi/fribidi.git fribidi >/dev/null 2>&1 \
    && echo "✅ Download completed successfully" \
    && echo "------------------------------------------------------"

# Download libogg
RUN \
    echo "------------------------------------------------------" \
    && echo "🔄 Start downloading libogg" \
    && retry git clone --branch v${libogg_version} https://github.com/xiph/ogg.git libogg \
    && echo "✅ Download completed successfully" \
    && echo "------------------------------------------------------"

# Download openssl
#
# 4.0.4 (2026-12-01) carries the fixes of OpenSSL's advisories of 2026-11-10,
# -17 and -24: CVE-2026-88822, -88823, -95691, -95692, -107496 (11-10),
# -35190, -107493, -124709 (11-17), -107494, -121482, -84784, -84785, -84786
# (11-24), and the AES-SIV fix a35cd3a5 (CVE-2026-120666).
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
    && retry git clone --branch ${fontconfig_version} https://github.com/NoMercy-CI-Mirrors/fontconfig.git fontconfig \
    && echo "✅ Download completed successfully" \
    && echo "------------------------------------------------------"

# Download libpciaccess
RUN \
    echo "------------------------------------------------------" \
    && echo "🔄 Start downloading libpciaccess" \
    && retry git clone --branch libpciaccess-${libpciaccess_version} https://github.com/NoMercy-CI-Mirrors/libpciaccess.git libpciaccess \
    && echo "✅ Download completed successfully" \
    && echo "------------------------------------------------------"

# Download xcbproto
RUN \
    echo "------------------------------------------------------" \
    && echo "🔄 Start downloading xcbproto" \
    && retry git clone --branch xcb-proto-${xcbproto_version} https://github.com/NoMercy-CI-Mirrors/xcbproto.git xcbproto \
    && echo "✅ Download completed successfully" \
    && echo "------------------------------------------------------"

# Download xproto
RUN \
    echo "------------------------------------------------------" \
    && echo "🔄 Start downloading xproto" \
    && retry git clone --branch xorgproto-${xorgproto_version} https://github.com/NoMercy-CI-Mirrors/xorgproto.git xproto \
    && echo "✅ Download completed successfully" \
    && echo "------------------------------------------------------"

# Download xtrans
RUN \
    echo "------------------------------------------------------" \
    && echo "🔄 Start downloading xtrans" \
    && retry git clone --branch xtrans-${xtranx_version} https://github.com/NoMercy-CI-Mirrors/libxtrans.git libxtrans \
    && echo "✅ Download completed successfully" \
    && echo "------------------------------------------------------"

# Download libxcb
RUN \
    echo "------------------------------------------------------" \
    && echo "🔄 Start downloading libxcb" \
    && retry git clone --branch libxcb-${libxcb_version} https://github.com/NoMercy-CI-Mirrors/libxcb.git libxcb \
    && echo "✅ Download completed successfully" \
    && echo "------------------------------------------------------"

# Download libx11
RUN \
    echo "------------------------------------------------------" \
    && echo "🔄 Start downloading libx11" \
    && retry git clone --branch libX11-${libx11_version} https://github.com/NoMercy-CI-Mirrors/libx11.git libx11 \
    && echo "✅ Download completed successfully" \
    && echo "------------------------------------------------------"

# Download libxfixes
RUN \
    echo "------------------------------------------------------" \
    && echo "🔄 Start downloading libxfixes" \
    && retry git clone --branch libXfixes-${libXfixed_version} https://github.com/NoMercy-CI-Mirrors/libxfixes.git /build/libxfixes \
    && echo "✅ Download completed successfully" \
    && echo "------------------------------------------------------"

# Download libdrm
RUN \
    echo "------------------------------------------------------" \
    && echo "🔄 Start downloading libdrm" \
    && retry git clone --branch libdrm-${libdrm_version} https://github.com/NoMercy-CI-Mirrors/drm.git libdrm \
    && echo "✅ Download completed successfully" \
    && echo "------------------------------------------------------"

# Download harfbuzz
RUN \
    echo "------------------------------------------------------" \
    && echo "🔄 Start downloading harfbuzz" \
    && retry git clone --branch ${harfbuzz_version} https://github.com/harfbuzz/harfbuzz.git harfbuzz \
    && echo "✅ Download completed successfully" \
    && echo "------------------------------------------------------"

# Download vulkan-headers
RUN \
    echo "------------------------------------------------------" \
    && echo "🔄 Start downloading vulkan-headers" \
    && retry git clone --branch v${vulkan_headers_version} https://github.com/KhronosGroup/Vulkan-Headers.git vulkan-headers \
    && echo "✅ Download completed successfully" \
    && echo "------------------------------------------------------"

# Download libudfread
RUN \
    echo "------------------------------------------------------" \
    && echo "🔄 Start downloading libudfread" \
    && retry git clone --branch ${libudfread_version} https://github.com/NoMercy-CI-Mirrors/libudfread.git libudfread \
    && echo "✅ Download completed successfully" \
    && echo "------------------------------------------------------"

# Download libvorbis
RUN \
    echo "------------------------------------------------------" \
    && echo "🔄 Start downloading libvorbis" \
    && retry git clone --branch v${libvorbis_version} https://github.com/xiph/vorbis.git libvorbis \
    && echo "✅ Download completed successfully" \
    && echo "------------------------------------------------------"

# Download libvmaf
RUN \
    echo "------------------------------------------------------" \
    && echo "🔄 Start downloading libvmaf" \
    && retry git clone --branch v${libvmaf_version} https://github.com/Netflix/vmaf.git libvmaf \
    && echo "✅ Download completed successfully" \
    && echo "------------------------------------------------------"

# Download avisynth
RUN \
    echo "------------------------------------------------------" \
    && echo "🔄 Start downloading avisynth" \
    && retry git clone --branch v${avisynth_version} https://github.com/AviSynth/AviSynthPlus.git avisynth \
    && echo "✅ Download completed successfully" \
    && echo "------------------------------------------------------"

# Download chromaprint
RUN \
    echo "------------------------------------------------------" \
    && echo "🔄 Start downloading chromaprint" \
    && retry git clone --branch v${chromaprint_version} https://github.com/acoustid/chromaprint.git chromaprint \
    && echo "✅ Download completed successfully" \
    && echo "------------------------------------------------------"

# Download shaderc
RUN \
    echo "------------------------------------------------------" \
    && echo "🔄 Start downloading shaderc" \
    && retry git clone --branch v${shaderc_version} https://github.com/google/shaderc.git shaderc \
    && echo "✅ Download completed successfully" \
    && echo "------------------------------------------------------"

# Download libass
RUN \
    echo "------------------------------------------------------" \
    && echo "🔄 Start downloading libass" \
    && retry git clone --branch ${libass_version} https://github.com/libass/libass.git libass \
    && echo "✅ Download completed successfully" \
    && echo "------------------------------------------------------"

# Download libva
RUN \
    echo "------------------------------------------------------" \
    && echo "🔄 Start downloading libva" \
    && retry git clone --branch ${libva_version} https://github.com/intel/libva.git libva \
    && echo "✅ Download completed successfully" \
    && echo "------------------------------------------------------"

# Download libgpg-error
RUN \
    echo "------------------------------------------------------" \
    && echo "🔄 Start downloading libgpg-error" \
    && retry git clone --branch libgpg-error-${libgpg_error_version} https://github.com/gpg/libgpg-error.git libgpg-error \
    && echo "✅ Download completed successfully" \
    && echo "------------------------------------------------------"

# Download libgcrypt
RUN \
    echo "------------------------------------------------------" \
    && echo "🔄 Start downloading libgcrypt" \
    && retry git clone --branch libgcrypt-${libgcrypt_version} https://github.com/gpg/libgcrypt.git libgcrypt \
    && echo "✅ Download completed successfully" \
    && echo "------------------------------------------------------"

# Download libbdplus
RUN \
    echo "------------------------------------------------------" \
    && echo "🔄 Start downloading libbdplus" \
    && retry git clone --branch ${libbdplus_version} https://github.com/NoMercy-CI-Mirrors/libbdplus.git libbdplus \
    && echo "✅ Download completed successfully" \
    && echo "------------------------------------------------------"

# Download libaacs
RUN \
    echo "------------------------------------------------------" \
    && echo "🔄 Start downloading libaacs" \
    && retry git clone --branch ${libaacs_version} https://github.com/NoMercy-CI-Mirrors/libaacs.git libaacs \
    && echo "✅ Download completed successfully" \
    && echo "------------------------------------------------------"

# Download libbluray
RUN \
    echo "------------------------------------------------------" \
    && echo "🔄 Start downloading libbluray" \
    && retry git clone --branch ${libbluray_version} https://github.com/NoMercy-CI-Mirrors/libbluray.git libbluray \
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
    && retry git clone --branch ${libcdio_version} https://github.com/libcdio/libcdio.git libcdio \
    && echo "✅ Download completed successfully" \
    && echo "------------------------------------------------------"

# Download libcdio-paranoia
RUN \
    echo "------------------------------------------------------" \
    && echo "🔄 Start downloading libcdio-paranoia" \
    && retry git clone --branch release-10.2+${libcdio_paranoia_version} https://github.com/libcdio/libcdio-paranoia.git libcdio-paranoia \
    && echo "✅ Download completed successfully" \
    && echo "------------------------------------------------------"

# Download dav1d
RUN \
    echo "------------------------------------------------------" \
    && echo "🔄 Start downloading dav1d" \
    && retry git clone --branch ${dav1d_version} https://github.com/NoMercy-CI-Mirrors/dav1d.git libdav1d \
    && echo "✅ Download completed successfully" \
    && echo "------------------------------------------------------"

# Download dav2
RUN \
    echo "------------------------------------------------------" \
    && echo "🔄 Start downloading davs2" \
    && retry git clone --branch ${davs2_version} https://github.com/pkuvcl/davs2.git libdavs2 \
    && echo "✅ Download completed successfully" \
    && echo "------------------------------------------------------"

# Download rav1e
RUN \
    echo "------------------------------------------------------" \
    && echo "🔄 Start downloading rav1e" \
    && retry git clone --branch v${rav1e_version} https://github.com/xiph/rav1e.git librav1e \
    && echo "✅ Download completed successfully" \
    && echo "------------------------------------------------------"

# Download libsrt
RUN \
    echo "------------------------------------------------------" \
    && echo "🔄 Start downloading libsrt" \
    && retry git clone --branch v${libsrt_version} https://github.com/Haivision/srt.git libsrt \
    && echo "✅ Download completed successfully" \
    && echo "------------------------------------------------------"

# Download twolame
RUN \
    echo "------------------------------------------------------" \
    && echo "🔄 Start downloading twolame" \
    && retry git clone --branch ${twolame_version} https://github.com/njh/twolame.git twolame \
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
    && retry wget -O fdk-aac.tar.gz https://github.com/mstorsjo/fdk-aac/archive/v${fdk_aac_version}.tar.gz \
    && tar -xzf fdk-aac.tar.gz >/dev/null 2>&1 && rm fdk-aac.tar.gz && mv fdk-aac-* fdk-aac \
    && echo "✅ Download completed successfully" \
    && echo "------------------------------------------------------"

# Download Opus
RUN \
    echo "------------------------------------------------------" \
    && echo "🔄 Start downloading opus" \
    && retry git clone --branch v${opus_version} https://github.com/xiph/opus.git opus \
    && echo "✅ Download completed successfully" \
    && echo "------------------------------------------------------"

# Download libaom
RUN \
    echo "------------------------------------------------------" \
    && echo "🔄 Start downloading libaom" \
    && retry git clone --branch v${libaom_version} https://github.com/NoMercy-CI-Mirrors/aom.git libaom \
    && echo "✅ Download completed successfully" \
    && echo "------------------------------------------------------"

# Download libtheora
RUN \
    echo "------------------------------------------------------" \
    && echo "🔄 Start downloading libtheora" \
    && retry git clone --branch v${libtheora_version} https://github.com/xiph/theora.git libtheora \
    && echo "✅ Download completed successfully" \
    && echo "------------------------------------------------------"

# Download libsvtav1
RUN \
    echo "------------------------------------------------------" \
    && echo "🔄 Start downloading libsvtav1" \
    && retry git clone --branch v${libsvtav1_version} https://github.com/NoMercy-CI-Mirrors/SVT-AV1.git libsvtav1 \
    && echo "✅ Download completed successfully" \
    && echo "------------------------------------------------------"

# Download libvpx
RUN \
    echo "------------------------------------------------------" \
    && echo "🔄 Start downloading libvpx" \
    && retry git clone --branch v${libvpx_version} https://github.com/NoMercy-CI-Mirrors/libvpx.git libvpx \
    && echo "✅ Download completed successfully" \
    && echo "------------------------------------------------------"

# Download x264
RUN \
    echo "------------------------------------------------------" \
    && echo "🔄 Start downloading x264" \
    && retry git clone --branch ${x264_version} https://github.com/NoMercy-CI-Mirrors/x264.git x264 \
    && echo "✅ Download completed successfully" \
    && echo "------------------------------------------------------"

# Download x265
RUN \
    echo "------------------------------------------------------" \
    && echo "🔄 Start downloading x265" \
    && retry git clone --branch ${x265_version} https://github.com/NoMercy-CI-Mirrors/x265_git.git x265 \
    && echo "✅ Download completed successfully" \
    && echo "------------------------------------------------------"

# Download xavs2
RUN \
    echo "------------------------------------------------------" \
    && echo "🔄 Start downloading xavs2" \
    && retry git clone --branch ${xavs2_version} https://github.com/pkuvcl/xavs2.git libxavs2 \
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
    && retry git clone --branch v${openjpeg_version} https://github.com/uclouvain/openjpeg.git openjpeg \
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
    && retry git clone --branch release-${zimg_version} https://github.com/sekrit-twc/zimg.git zimg \
    && echo "✅ Download completed successfully" \
    && echo "------------------------------------------------------"

# Download frei0r
RUN \
    echo "------------------------------------------------------" \
    && echo "🔄 Start downloading frei0r" \
    && retry git clone --branch v${frei0r_version} https://github.com/dyne/frei0r.git frei0r \
    && echo "✅ Download completed successfully" \
    && echo "------------------------------------------------------"

# Download libvpl
RUN \
    echo "------------------------------------------------------" \
    && echo "🔄 Start downloading libvpl" \
    && retry git clone --branch v${libvpl_version} https://github.com/intel/libvpl.git libvpl \
    && echo "✅ Download completed successfully" \
    && echo "------------------------------------------------------"

# Download amf
RUN \
    echo "------------------------------------------------------" \
    && echo "🔄 Start downloading amf" \
    && retry git clone --branch v${amf_version} https://github.com/GPUOpen-LibrariesAndSDKs/AMF.git amf \
    && echo "✅ Download completed successfully" \
    && echo "------------------------------------------------------"

# Download ffnvcodec
RUN \
    echo "------------------------------------------------------" \
    && echo "🔄 Start downloading ffnvcodec" \
    && retry git clone --branch n${nvcodec_version} https://github.com/FFmpeg/nv-codec-headers.git ffnvcodec \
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
    && retry git clone --branch 3.2.1 https://github.com/libjpeg-turbo/libjpeg-turbo.git /build/libjpeg-turbo \
    && echo "✅ Download completed successfully" \
    && echo "------------------------------------------------------"

# Download libtiff
RUN \
    echo "------------------------------------------------------" \
    && echo "🔄 Start downloading libtiff" \
    && retry git clone --branch v4.7.2 https://github.com/NoMercy-CI-Mirrors/libtiff.git /build/libtiff \
    && echo "✅ Download completed successfully" \
    && echo "------------------------------------------------------"

# Download leptonica
RUN \
    echo "------------------------------------------------------" \
    && echo "🔄 Start downloading leptonica" \
    && retry git clone --branch ${leptonica_version} https://github.com/DanBloomberg/leptonica.git leptonica \
    && echo "✅ Download completed successfully" \
    && echo "------------------------------------------------------"

# Download libtesseract (for OCR)
RUN \
    echo "------------------------------------------------------" \
    && echo "🔄 Start downloading libtesseract" \
    && retry git clone --branch ${libtesseract_version} https://github.com/tesseract-ocr/tesseract.git libtesseract \
    && echo "✅ Download completed successfully" \
    && echo "------------------------------------------------------"

# Download SDL2
RUN \
    echo "------------------------------------------------------" \
    && echo "🔄 Start downloading SDL2" \
    && retry git clone --branch release-${sdl2_version} https://github.com/libsdl-org/SDL.git sdl2 \
    && echo "✅ Download completed successfully" \
    && echo "------------------------------------------------------"

# Download spirv-cross
RUN \
    echo "------------------------------------------------------" \
    && echo "🔄 Start downloading spirv-cross" \
    && retry git clone https://github.com/KhronosGroup/SPIRV-Cross.git spirv-cross \
    && cd spirv-cross && git checkout ${spirv_cross_checkout} >/dev/null 2>&1 && cd .. \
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
    # A detached HEAD is fine: 45-vulkan.sh only runs `git submodule update
    # --init --recursive`, which works from one, and never names the branch.
    && retry git clone --branch v${libplacebo_version} https://github.com/NoMercy-CI-Mirrors/libplacebo.git libplacebo \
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
